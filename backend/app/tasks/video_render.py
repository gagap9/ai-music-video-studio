import logging
import subprocess
import tempfile
import uuid
from pathlib import Path

from app.core.config import settings
from app.core.database import SessionLocal
from app.models.media import MediaAsset
from app.models.project import Project
from app.models.video import VideoGeneration, VideoRender, VideoScene
from app.services.object_storage import ObjectStorage
from app.tasks.celery_app import celery_app

logger = logging.getLogger(__name__)


def _render_dimensions(aspect_ratio: str) -> tuple[int, int]:
    if aspect_ratio == "16:9":
        return 1280, 720
    if aspect_ratio == "9:16":
        return 720, 1280
    raise ValueError("Final rendering supports only 16:9 or 9:16 projects.")


def _build_filter_graph(
    scene_durations: list[float],
    *,
    width: int,
    height: int,
    fps: int,
    audio_input_index: int,
    total_duration: float,
) -> str:
    filters: list[str] = []
    concat_inputs: list[str] = []

    for index, duration in enumerate(scene_durations):
        label = f"v{index}"
        filters.append(
            f"[{index}:v:0]"
            f"trim=start=0:duration={duration:.6f},"
            "setpts=PTS-STARTPTS,"
            f"scale={width}:{height}:force_original_aspect_ratio=increase,"
            f"crop={width}:{height},"
            "setsar=1,"
            f"fps={fps},"
            "format=yuv420p"
            f"[{label}]"
        )
        concat_inputs.append(f"[{label}]")

    filters.append(
        "".join(concat_inputs)
        + f"concat=n={len(scene_durations)}:v=1:a=0[vout]"
    )
    filters.append(
        f"[{audio_input_index}:a:0]"
        f"atrim=duration={total_duration:.6f},"
        "asetpts=PTS-STARTPTS,"
        "aresample=async=1:first_pts=0"
        "[aout]"
    )
    return ";".join(filters)


@celery_app.task(
    bind=True,
    name="app.tasks.video_render.render_final_video",
    acks_late=True,
    reject_on_worker_lost=True,
)
def render_final_video(self, render_id: str) -> None:
    """Join generated scene clips and mux the original MP3 as final soundtrack."""
    db = SessionLocal()
    temp_paths: list[str] = []
    uploaded_storage_key: str | None = None

    try:
        render = db.query(VideoRender).filter(VideoRender.id == render_id).first()
        if render is None:
            logger.warning("Video render %s no longer exists", render_id)
            return
        if render.status == "completed" and render.output_asset_id:
            return

        generation = db.query(VideoGeneration).filter(
            VideoGeneration.id == render.generation_id,
            VideoGeneration.user_id == render.user_id,
        ).first()
        if generation is None:
            raise RuntimeError("Video generation for this render no longer exists.")
        if generation.status != "completed":
            raise RuntimeError("All AI scenes must finish before final rendering.")

        project = db.query(Project).filter(
            Project.id == render.project_id,
            Project.user_id == render.user_id,
        ).first()
        if project is None:
            raise RuntimeError("Project for this render no longer exists.")

        scenes = (
            db.query(VideoScene)
            .filter(VideoScene.generation_id == generation.id)
            .order_by(VideoScene.sequence.asc())
            .all()
        )
        if not scenes or any(
            scene.status != "completed" or not scene.generated_asset_id
            for scene in scenes
        ):
            raise RuntimeError("One or more AI scenes are not ready for rendering.")

        music_asset = db.query(MediaAsset).filter(
            MediaAsset.id == generation.music_asset_id,
            MediaAsset.user_id == render.user_id,
            MediaAsset.project_id == render.project_id,
            MediaAsset.purpose == "music_track",
        ).first()
        if music_asset is None:
            raise RuntimeError("Original MP3 soundtrack could not be found.")

        render.status = "processing"
        render.error_message = None
        db.commit()

        storage = ObjectStorage()
        scene_paths: list[str] = []
        scene_durations: list[float] = []
        expected_cursor = 0.0

        for scene in scenes:
            duration = round(scene.end_seconds - scene.start_seconds, 6)
            if duration <= 0:
                raise RuntimeError(f"Scene {scene.sequence} has an invalid timeline range.")
            if abs(scene.start_seconds - expected_cursor) > 0.02:
                raise RuntimeError(
                    f"Scene {scene.sequence} does not line up with the previous scene."
                )
            expected_cursor = scene.end_seconds

            scene_asset = db.query(MediaAsset).filter(
                MediaAsset.id == scene.generated_asset_id,
                MediaAsset.user_id == render.user_id,
                MediaAsset.project_id == render.project_id,
                MediaAsset.purpose == "generated_video",
            ).first()
            if scene_asset is None:
                raise RuntimeError(
                    f"Generated video file for scene {scene.sequence} is missing."
                )

            scene_path, is_temporary = storage.materialize(scene_asset.storage_key)
            if is_temporary:
                temp_paths.append(scene_path)
            scene_paths.append(scene_path)
            scene_durations.append(duration)

        total_duration = float(generation.total_duration_seconds)
        if abs(expected_cursor - total_duration) > 0.05:
            raise RuntimeError(
                "Scene timeline does not cover the full analyzed music duration."
            )

        music_path, is_temporary = storage.materialize(music_asset.storage_key)
        if is_temporary:
            temp_paths.append(music_path)

        width, height = _render_dimensions(project.aspect_ratio)
        fps = max(1, min(int(project.fps), 60))

        output_handle = tempfile.NamedTemporaryFile(
            prefix="music-video-final-",
            suffix=".mp4",
            delete=False,
        )
        output_path = output_handle.name
        output_handle.close()
        temp_paths.append(output_path)

        audio_input_index = len(scene_paths)
        filter_graph = _build_filter_graph(
            scene_durations,
            width=width,
            height=height,
            fps=fps,
            audio_input_index=audio_input_index,
            total_duration=total_duration,
        )

        command = ["ffmpeg", "-hide_banner", "-y"]
        for path in scene_paths:
            command.extend(["-i", path])
        command.extend(["-i", music_path])
        command.extend(
            [
                "-filter_complex",
                filter_graph,
                "-map",
                "[vout]",
                "-map",
                "[aout]",
                "-t",
                f"{total_duration:.6f}",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-crf",
                "20",
                "-pix_fmt",
                "yuv420p",
                "-r",
                str(fps),
                "-c:a",
                "aac",
                "-b:a",
                "192k",
                "-ar",
                "48000",
                "-movflags",
                "+faststart",
                "-max_muxing_queue_size",
                "1024",
                output_path,
            ]
        )

        try:
            completed = subprocess.run(
                command,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=settings.render_job_timeout_seconds,
            )
        except subprocess.TimeoutExpired as exc:
            raise RuntimeError(
                "Final rendering timed out. Try again after freeing CPU and disk resources."
            ) from exc
        except subprocess.CalledProcessError as exc:
            stderr = (exc.stderr or "")[-3500:]
            raise RuntimeError(f"FFmpeg final rendering failed: {stderr}") from exc
        except FileNotFoundError as exc:
            raise RuntimeError("FFmpeg is not installed in the backend worker.") from exc

        output_size = Path(output_path).stat().st_size
        max_bytes = settings.max_final_video_mb * 1024 * 1024
        if output_size <= 0:
            raise RuntimeError("FFmpeg produced an empty final video.")
        if output_size > max_bytes:
            raise RuntimeError(
                f"Final MP4 exceeds MAX_FINAL_VIDEO_MB ({settings.max_final_video_mb} MB)."
            )

        uploaded_storage_key = (
            f"{render.user_id}/final_video/{uuid.uuid4().hex}.mp4"
        )
        with open(output_path, "rb") as source:
            storage.save(source, uploaded_storage_key, "video/mp4")

        output_asset = MediaAsset(
            user_id=render.user_id,
            project_id=render.project_id,
            purpose="final_video",
            original_filename=f"music-video-{generation.id[:8]}.mp4",
            storage_key=uploaded_storage_key,
            content_type="video/mp4",
            size_bytes=output_size,
        )
        db.add(output_asset)
        db.flush()

        render.output_asset_id = output_asset.id
        render.status = "completed"
        render.error_message = None
        db.commit()
        uploaded_storage_key = None
    except Exception as exc:
        logger.exception("Final video render failed for %s", render_id)
        db.rollback()
        render = db.query(VideoRender).filter(VideoRender.id == render_id).first()
        if render is not None:
            render.status = "failed"
            render.error_message = str(exc)[-4000:]
            db.commit()
    finally:
        if uploaded_storage_key:
            try:
                ObjectStorage().delete(uploaded_storage_key)
            except Exception:
                logger.exception("Could not remove orphaned final video: %s", uploaded_storage_key)
        for path in temp_paths:
            Path(path).unlink(missing_ok=True)
        db.close()
