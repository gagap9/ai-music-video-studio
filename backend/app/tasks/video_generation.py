import logging
import os
import subprocess
import tempfile
import uuid
from pathlib import Path

import fal_client
import httpx

from app.core.config import settings
from app.core.database import SessionLocal
from app.models.media import MediaAsset
from app.models.video import VideoGeneration, VideoScene
from app.services.object_storage import ObjectStorage
from app.tasks.celery_app import celery_app

logger = logging.getLogger(__name__)

NEGATIVE_PROMPT = (
    "low resolution, blurry, flicker, unstable face, changing identity, "
    "deformed hands, extra fingers, missing fingers, malformed instrument, "
    "duplicated limbs, unnatural posture, watermark, text, subtitles"
)


def _download_video(url: str) -> tuple[str, int]:
    handle = tempfile.NamedTemporaryFile(prefix="generated-scene-", suffix=".mp4", delete=False)
    path = handle.name
    total = 0
    limit = settings.max_generated_video_mb * 1024 * 1024
    try:
        with handle, httpx.stream("GET", url, timeout=300.0, follow_redirects=True) as response:
            response.raise_for_status()
            content_type = response.headers.get("content-type", "").lower()
            if content_type and "video/" not in content_type and "octet-stream" not in content_type:
                raise RuntimeError("Video provider returned an unexpected file type.")
            for chunk in response.iter_bytes():
                total += len(chunk)
                if total > limit:
                    raise RuntimeError("Generated clip exceeds the configured file size limit.")
                handle.write(chunk)
        if total == 0:
            raise RuntimeError("Video provider returned an empty clip.")
        return path, total
    except Exception:
        Path(path).unlink(missing_ok=True)
        raise


@celery_app.task(
    bind=True,
    name="app.tasks.video_generation.generate_video_job",
    acks_late=True,
    reject_on_worker_lost=True,
)
def generate_video_job(self, generation_id: str) -> None:
    db = SessionLocal()
    active_scene: VideoScene | None = None
    temp_paths: list[str] = []

    try:
        generation = db.query(VideoGeneration).filter(
            VideoGeneration.id == generation_id
        ).first()
        if generation is None:
            logger.warning("Video generation %s no longer exists", generation_id)
            return
        if generation.status == "completed":
            return
        if not settings.fal_key:
            raise RuntimeError("FAL_KEY is not configured on the backend worker.")

        os.environ["FAL_KEY"] = settings.fal_key
        generation.status = "processing"
        generation.error_message = None
        db.commit()

        storage = ObjectStorage()
        music_asset = db.query(MediaAsset).filter(
            MediaAsset.id == generation.music_asset_id,
            MediaAsset.user_id == generation.user_id,
            MediaAsset.purpose == "music_track",
        ).first()
        if music_asset is None:
            raise RuntimeError("Source music track is missing.")

        music_path, delete_music = storage.materialize(music_asset.storage_key)
        if delete_music:
            temp_paths.append(music_path)

        scenes = (
            db.query(VideoScene)
            .filter(VideoScene.generation_id == generation.id)
            .order_by(VideoScene.sequence.asc())
            .all()
        )

        for scene in scenes:
            if scene.status == "completed" and scene.generated_asset_id:
                continue

            active_scene = scene
            scene.status = "processing"
            scene.error_message = None
            db.commit()

            reference = db.query(MediaAsset).filter(
                MediaAsset.id == scene.reference_asset_id,
                MediaAsset.user_id == generation.user_id,
                MediaAsset.purpose == "character_reference",
            ).first()
            if reference is None:
                raise RuntimeError(f"Reference image for scene {scene.sequence} is missing.")

            image_path, delete_image = storage.materialize(reference.storage_key)
            if delete_image:
                temp_paths.append(image_path)

            image_url = fal_client.upload_file(image_path)

            # Extract the exact music interval for this clip. Wan 2.7 accepts
            # a 2-30 second MP3/WAV driving-audio input (max 15 MB).
            audio_fd, audio_segment_path = tempfile.mkstemp(
                prefix=f"scene-{scene.sequence:03d}-",
                suffix=".mp3",
            )
            os.close(audio_fd)
            temp_paths.append(audio_segment_path)
            try:
                subprocess.run(
                    [
                        "ffmpeg",
                        "-y",
                        "-ss",
                        str(scene.start_seconds),
                        "-i",
                        music_path,
                        "-t",
                        str(scene.duration_seconds),
                        "-vn",
                        "-ac",
                        "2",
                        "-ar",
                        "44100",
                        "-b:a",
                        "192k",
                        audio_segment_path,
                    ],
                    check=True,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.PIPE,
                    timeout=180,
                )
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, FileNotFoundError) as exc:
                raise RuntimeError(
                    f"Could not extract the music segment for scene {scene.sequence}."
                ) from exc

            audio_size = Path(audio_segment_path).stat().st_size
            if audio_size == 0 or audio_size > 15 * 1024 * 1024:
                raise RuntimeError(
                    f"Driving audio for scene {scene.sequence} is empty or exceeds 15 MB."
                )
            audio_url = fal_client.upload_file(audio_segment_path)

            arguments = {
                "prompt": scene.prompt,
                "image_url": image_url,
                "audio_url": audio_url,
                "resolution": generation.resolution,
                "duration": scene.duration_seconds,
                "negative_prompt": NEGATIVE_PROMPT,
                "enable_prompt_expansion": True,
                "enable_safety_checker": True,
            }
            result = fal_client.subscribe(generation.model_id, arguments=arguments)
            video_data = result.get("video") if isinstance(result, dict) else None
            video_url = video_data.get("url") if isinstance(video_data, dict) else None
            if not video_url:
                raise RuntimeError(f"Video provider returned no clip for scene {scene.sequence}.")

            output_path, size_bytes = _download_video(video_url)
            temp_paths.append(output_path)
            storage_key = (
                f"{generation.user_id}/generated_video/{uuid.uuid4().hex}.mp4"
            )
            with open(output_path, "rb") as source:
                storage.save(source, storage_key, "video/mp4")

            output_asset = MediaAsset(
                user_id=generation.user_id,
                project_id=generation.project_id,
                purpose="generated_video",
                original_filename=f"scene-{scene.sequence:03d}.mp4",
                storage_key=storage_key,
                content_type="video/mp4",
                size_bytes=size_bytes,
            )
            db.add(output_asset)
            db.flush()

            scene.generated_asset_id = output_asset.id
            scene.status = "completed"
            scene.result_json = {
                "provider": generation.provider,
                "model_id": generation.model_id,
                "seed": result.get("seed") if isinstance(result, dict) else None,
                "actual_prompt": (
                    result.get("actual_prompt") if isinstance(result, dict) else None
                ),
            }
            generation.completed_scenes = (
                db.query(VideoScene)
                .filter(
                    VideoScene.generation_id == generation.id,
                    VideoScene.status == "completed",
                    VideoScene.id != scene.id,
                )
                .count()
                + 1
            )
            db.commit()
            active_scene = None

        generation.status = "completed"
        generation.completed_scenes = generation.total_scenes
        generation.error_message = None
        db.commit()
    except Exception as exc:
        logger.exception("Video generation failed for %s", generation_id)
        db.rollback()
        generation = db.query(VideoGeneration).filter(
            VideoGeneration.id == generation_id
        ).first()
        if generation is not None:
            generation.status = "failed"
            generation.error_message = str(exc)[:1000]
            if active_scene is not None:
                failed_scene = db.query(VideoScene).filter(
                    VideoScene.id == active_scene.id
                ).first()
                if failed_scene is not None:
                    failed_scene.status = "failed"
                    failed_scene.error_message = str(exc)[:1000]
            db.commit()
    finally:
        for path in temp_paths:
            Path(path).unlink(missing_ok=True)
        db.close()
