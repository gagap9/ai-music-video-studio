import logging
import random
import tempfile
import uuid
from pathlib import Path

from app.core.database import SessionLocal
from app.models.media import MediaAsset
from app.models.project import Project
from app.models.video import VideoGeneration, VideoScene
from app.services.comfyui_client import ComfyUIClient
from app.services.object_storage import ObjectStorage
from app.tasks.celery_app import celery_app

logger = logging.getLogger(__name__)


@celery_app.task(
    bind=True,
    name="app.tasks.video_generation.generate_video_job",
    acks_late=True,
    reject_on_worker_lost=True,
)
def generate_video_job(self, generation_id: str) -> None:
    """Generate project scenes through a self-hosted ComfyUI instance."""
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

        comfy = ComfyUIClient()
        health = comfy.health()
        if not health.get("available"):
            raise RuntimeError(
                "Local ComfyUI is unavailable. Start ComfyUI and configure "
                f"COMFYUI_URL for the API and worker. Details: {health.get('error', 'unknown error')}"
            )

        generation.status = "processing"
        generation.error_message = None
        db.commit()

        storage = ObjectStorage()
        project = db.query(Project).filter(
            Project.id == generation.project_id,
            Project.user_id == generation.user_id,
        ).first()
        if project is None:
            raise RuntimeError("Project for this video generation no longer exists.")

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
                raise RuntimeError(
                    f"Reference image for scene {scene.sequence} is missing."
                )

            image_path, delete_image = storage.materialize(reference.storage_key)
            if delete_image:
                temp_paths.append(image_path)

            output_handle = tempfile.NamedTemporaryFile(
                prefix=f"comfy-scene-{scene.sequence:03d}-",
                suffix=".mp4",
                delete=False,
            )
            output_path = output_handle.name
            output_handle.close()
            temp_paths.append(output_path)

            generated_bytes = comfy.generate_image_to_video(
                image_path=image_path,
                prompt=scene.prompt,
                seed=random.randint(1, 2**63 - 1),
                aspect_ratio=project.aspect_ratio,
                destination=output_path,
            )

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
                size_bytes=generated_bytes,
            )
            db.add(output_asset)
            db.flush()

            scene.generated_asset_id = output_asset.id
            scene.status = "completed"
            scene.result_json = {
                "provider": "comfyui_local",
                "model_id": generation.model_id,
                "workflow": "wan2_2_5b_i2v_api",
                "fps": 24,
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
        logger.exception("Local ComfyUI video generation failed for %s", generation_id)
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
