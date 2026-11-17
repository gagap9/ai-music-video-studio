from datetime import datetime
from pathlib import Path
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.database import get_db
from app.dependencies import get_current_user
from app.models.band import Character
from app.models.media import MediaAsset, MusicAnalysis
from app.models.project import Project
from app.models.user import User
from app.models.video import VideoGeneration, VideoScene
from app.services.video_scenes import build_scene_prompt, build_scene_schedule
from app.tasks.video_generation import generate_video_job

router = APIRouter(tags=["Video Generation"])


class VideoGenerationCreate(BaseModel):
    music_asset_id: str
    music_analysis_id: str | None = None
    provider: Literal["alibaba", "fal", "comfyui"] | None = None
    scene_duration_seconds: Literal[5, 10, 15] = 5
    resolution: Literal["480p", "720p", "1080p"] = "480p"
    concept_prompt: str | None = Field(default=None, max_length=3000)
    confirm_paid_generation: bool = False


class PaidRetryConfirmation(BaseModel):
    confirm_paid_generation: bool = False


class VideoGenerationOut(BaseModel):
    id: str
    project_id: str
    music_asset_id: str
    music_analysis_id: str
    provider: str
    model_id: str
    status: str
    resolution: str
    scene_duration_seconds: int
    total_duration_seconds: float
    total_scenes: int
    completed_scenes: int
    error_message: str | None
    created_at: datetime
    updated_at: datetime

    model_config = {"from_attributes": True}


class VideoSceneOut(BaseModel):
    id: str
    sequence: int
    start_seconds: float
    end_seconds: float
    duration_seconds: int
    character_id: str | None
    reference_asset_id: str | None
    generated_asset_id: str | None
    prompt: str
    status: str
    error_message: str | None
    created_at: datetime

    model_config = {"from_attributes": True}


def _get_owned_generation(db: Session, user: User, generation_id: str) -> VideoGeneration:
    generation = db.query(VideoGeneration).filter(
        VideoGeneration.id == generation_id,
        VideoGeneration.user_id == user.id,
    ).first()
    if generation is None:
        raise HTTPException(status_code=404, detail="Video generation not found.")
    return generation


def _require_paid_confirmation(confirmed: bool) -> None:
    if not confirmed:
        raise HTTPException(
            status_code=428,
            detail=(
                "Video generation can incur provider charges. Set "
                "confirm_paid_generation=true to authorize the selected provider."
            ),
        )


def _resolve_provider(provider: str | None) -> tuple[str, str]:
    selected = (provider or settings.video_default_provider).strip().lower()
    if selected == "alibaba":
        if not settings.alibaba_api_key:
            raise HTTPException(
                status_code=503,
                detail="Alibaba Cloud is not configured. Set ALIBABA_API_KEY on the backend API and worker.",
            )
        return selected, settings.alibaba_video_model
    if selected == "fal":
        if not settings.fal_key:
            raise HTTPException(
                status_code=503,
                detail="fal.ai is not configured. Set FAL_KEY on the backend API and worker.",
            )
        return selected, settings.fal_video_model
    if selected == "comfyui":
        if not settings.runpod_api_key:
            raise HTTPException(
                status_code=503,
                detail="RunPod is not configured. Set RUNPOD_API_KEY on the backend API and worker.",
            )
        if not settings.runpod_ssh_public_key or not settings.runpod_ssh_private_key:
            raise HTTPException(
                status_code=503,
                detail=(
                    "Private RunPod SSH access is not configured. Set "
                    "RUNPOD_SSH_PUBLIC_KEY and RUNPOD_SSH_PRIVATE_KEY on the backend and worker."
                ),
            )
        if not settings.runpod_comfyui_workflow_path or not Path(
            settings.runpod_comfyui_workflow_path
        ).is_file():
            raise HTTPException(
                status_code=503,
                detail=(
                    "ComfyUI workflow is missing. Configure RUNPOD_COMFYUI_WORKFLOW_PATH "
                    "with an API-format Wan image-to-video workflow."
                ),
            )
        return selected, settings.runpod_comfyui_model
    raise HTTPException(status_code=422, detail="Unsupported video provider.")


@router.post(
    "/projects/{project_id}/video-generations",
    response_model=VideoGenerationOut,
    status_code=202,
)
def create_video_generation(
    project_id: str,
    payload: VideoGenerationCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    _require_paid_confirmation(payload.confirm_paid_generation)
    provider, model_id = _resolve_provider(payload.provider)
    if provider == "alibaba":
        if payload.resolution not in {"480p", "720p"}:
            raise HTTPException(
                status_code=422,
                detail="Alibaba Wan 2.2 I2V Flash supports 480p or 720p.",
            )
        if payload.scene_duration_seconds != 5:
            raise HTTPException(
                status_code=422,
                detail="Alibaba Wan 2.2 I2V Flash generates fixed five-second clips.",
            )
        effective_scene_duration = 5
        fixed_provider_duration = True
    elif provider == "comfyui":
        if payload.resolution not in {"480p", "720p"}:
            raise HTTPException(
                status_code=422,
                detail="RunPod ComfyUI workflow currently supports 480p or 720p.",
            )
        if payload.scene_duration_seconds != 5:
            raise HTTPException(
                status_code=422,
                detail="The bundled Wan 2.2 TI2V 5B workflow generates five-second clips.",
            )
        effective_scene_duration = 5
        fixed_provider_duration = False
    else:
        if payload.resolution not in {"720p", "1080p"}:
            raise HTTPException(
                status_code=422,
                detail="fal.ai Wan 2.7 supports 720p or 1080p in this application.",
            )
        effective_scene_duration = payload.scene_duration_seconds
        fixed_provider_duration = False

    project = db.query(Project).filter(
        Project.id == project_id, Project.user_id == user.id
    ).first()
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found.")

    music_asset = db.query(MediaAsset).filter(
        MediaAsset.id == payload.music_asset_id,
        MediaAsset.user_id == user.id,
        MediaAsset.project_id == project.id,
        MediaAsset.purpose == "music_track",
    ).first()
    if music_asset is None:
        raise HTTPException(status_code=404, detail="Project audio track not found.")

    analysis_query = db.query(MusicAnalysis).filter(
        MusicAnalysis.user_id == user.id,
        MusicAnalysis.project_id == project.id,
        MusicAnalysis.asset_id == music_asset.id,
        MusicAnalysis.status == "completed",
    )
    if payload.music_analysis_id:
        analysis_query = analysis_query.filter(
            MusicAnalysis.id == payload.music_analysis_id
        )
    analysis = analysis_query.order_by(MusicAnalysis.created_at.desc()).first()
    if analysis is None or not analysis.result_json:
        raise HTTPException(
            status_code=409,
            detail="Run and complete music analysis before generating the video.",
        )

    duration = analysis.result_json.get("duration_seconds")
    try:
        schedule = build_scene_schedule(
            float(duration),
            effective_scene_duration,
            fixed_provider_duration=fixed_provider_duration,
        )
    except (TypeError, ValueError) as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    if len(schedule) > settings.max_video_scenes_per_generation:
        raise HTTPException(
            status_code=422,
            detail=(
                f"This track requires {len(schedule)} clips; the current limit is "
                f"{settings.max_video_scenes_per_generation}. Increase scene duration "
                "or split the project."
            ),
        )

    if not project.band_id:
        raise HTTPException(
            status_code=409,
            detail="Assign a band to this project and upload character reference images first.",
        )

    characters = (
        db.query(Character)
        .filter(Character.band_id == project.band_id)
        .order_by(Character.name.asc())
        .all()
    )
    references: list[tuple[Character, MediaAsset]] = []
    for character in characters:
        reference = (
            db.query(MediaAsset)
            .filter(
                MediaAsset.user_id == user.id,
                MediaAsset.character_id == character.id,
                MediaAsset.purpose == "character_reference",
            )
            .order_by(MediaAsset.created_at.desc())
            .first()
        )
        if reference:
            references.append((character, reference))

    if not references:
        raise HTTPException(
            status_code=409,
            detail="Upload at least one character reference image before generating video.",
        )

    concept = (
        payload.concept_prompt
        or project.concept_prompt
        or "A cinematic music video featuring the project band."
    )
    bpm_value = analysis.result_json.get("bpm")
    bpm = float(bpm_value) if bpm_value else None

    generation = VideoGeneration(
        user_id=user.id,
        project_id=project.id,
        music_asset_id=music_asset.id,
        music_analysis_id=analysis.id,
        provider=provider,
        model_id=model_id,
        status="queued",
        resolution=payload.resolution,
        scene_duration_seconds=effective_scene_duration,
        total_duration_seconds=float(duration),
        total_scenes=len(schedule),
    )
    db.add(generation)
    db.flush()

    for index, segment in enumerate(schedule):
        character, reference = references[index % len(references)]
        prompt = build_scene_prompt(
            concept=concept,
            character_name=character.name,
            instrument=character.instrument,
            appearance=character.appearance_description,
            aspect_ratio=project.aspect_ratio,
            bpm=bpm,
            start_seconds=float(segment["start_seconds"]),
        )
        db.add(
            VideoScene(
                generation_id=generation.id,
                sequence=int(segment["sequence"]),
                start_seconds=float(segment["start_seconds"]),
                end_seconds=float(segment["end_seconds"]),
                duration_seconds=int(segment["duration_seconds"]),
                character_id=character.id,
                reference_asset_id=reference.id,
                prompt=prompt,
                status="queued",
            )
        )

    db.commit()
    db.refresh(generation)

    try:
        task = generate_video_job.delay(generation.id)
        generation.task_id = task.id
        db.commit()
        db.refresh(generation)
    except Exception as exc:
        generation.status = "failed"
        generation.error_message = "Video worker could not be reached."
        db.commit()
        raise HTTPException(
            status_code=503,
            detail="Video worker is unavailable. Please retry later.",
        ) from exc

    return generation


@router.get(
    "/projects/{project_id}/video-generations",
    response_model=list[VideoGenerationOut],
)
def list_video_generations(
    project_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    project = db.query(Project).filter(
        Project.id == project_id, Project.user_id == user.id
    ).first()
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found.")

    return (
        db.query(VideoGeneration)
        .filter(
            VideoGeneration.project_id == project_id,
            VideoGeneration.user_id == user.id,
        )
        .order_by(VideoGeneration.created_at.desc())
        .all()
    )


@router.get(
    "/video-generations/{generation_id}",
    response_model=VideoGenerationOut,
)
def get_video_generation(
    generation_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    return _get_owned_generation(db, user, generation_id)


@router.get(
    "/video-generations/{generation_id}/scenes",
    response_model=list[VideoSceneOut],
)
def list_video_scenes(
    generation_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    generation = _get_owned_generation(db, user, generation_id)
    return (
        db.query(VideoScene)
        .filter(VideoScene.generation_id == generation.id)
        .order_by(VideoScene.sequence.asc())
        .all()
    )


@router.post(
    "/video-generations/{generation_id}/retry",
    response_model=VideoGenerationOut,
    status_code=202,
)
def retry_video_generation(
    generation_id: str,
    payload: PaidRetryConfirmation,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    _require_paid_confirmation(payload.confirm_paid_generation)
    generation = _get_owned_generation(db, user, generation_id)
    _resolve_provider(generation.provider)
    if generation.status != "failed":
        raise HTTPException(
            status_code=409,
            detail="Only failed video generations can be retried.",
        )

    incomplete_scenes = (
        db.query(VideoScene)
        .filter(
            VideoScene.generation_id == generation.id,
            VideoScene.status != "completed",
        )
        .all()
    )
    if not incomplete_scenes:
        raise HTTPException(status_code=409, detail="No incomplete scenes are available.")

    for scene in incomplete_scenes:
        scene.status = "queued"
        scene.error_message = None
    generation.status = "queued"
    generation.error_message = None
    db.commit()

    try:
        task = generate_video_job.delay(generation.id)
        generation.task_id = task.id
        db.commit()
        db.refresh(generation)
    except Exception as exc:
        generation.status = "failed"
        generation.error_message = "Video worker could not be reached."
        db.commit()
        raise HTTPException(
            status_code=503,
            detail="Video worker is unavailable. Please retry later.",
        ) from exc

    return generation
