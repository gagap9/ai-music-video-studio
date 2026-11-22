from datetime import datetime, timedelta, timezone
from urllib.parse import quote

import jwt
from jwt import InvalidTokenError
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse, RedirectResponse
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.database import get_db
from app.dependencies import get_current_user
from app.models.band import Character
from app.models.media import MediaAsset, MusicAnalysis
from app.models.project import Project
from app.models.user import User
from app.models.video import VideoGeneration, VideoScene, VideoRender
from app.services.video_scenes import build_scene_prompt, build_scene_schedule
from app.services.comfyui_client import ComfyUIClient
from app.services.object_storage import ObjectStorage
from app.tasks.video_generation import generate_video_job
from app.tasks.video_render import render_final_video

router = APIRouter(tags=["Video Generation"])


class VideoGenerationCreate(BaseModel):
    music_asset_id: str
    music_analysis_id: str | None = None
    scene_duration_seconds: Literal[5] = 5
    resolution: Literal["720p"] = "720p"
    concept_prompt: str | None = Field(default=None, max_length=3000)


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



class VideoRenderOut(BaseModel):
    id: str
    generation_id: str
    project_id: str
    output_asset_id: str | None
    status: str
    resolution: str
    aspect_ratio: str
    fps: int
    total_duration_seconds: float
    error_message: str | None
    created_at: datetime
    updated_at: datetime
    download_path: str | None

    model_config = {"from_attributes": True}


def _serialize_render(render: VideoRender) -> VideoRenderOut:
    return VideoRenderOut(
        id=render.id,
        generation_id=render.generation_id,
        project_id=render.project_id,
        output_asset_id=render.output_asset_id,
        status=render.status,
        resolution=render.resolution,
        aspect_ratio=render.aspect_ratio,
        fps=render.fps,
        total_duration_seconds=render.total_duration_seconds,
        error_message=render.error_message,
        created_at=render.created_at,
        updated_at=render.updated_at,
        download_path=(
            f"/api/v1/assets/{render.output_asset_id}/download"
            if render.output_asset_id
            else None
        ),
    )

def _get_owned_generation(db: Session, user: User, generation_id: str) -> VideoGeneration:
    generation = db.query(VideoGeneration).filter(
        VideoGeneration.id == generation_id,
        VideoGeneration.user_id == user.id,
    ).first()
    if generation is None:
        raise HTTPException(status_code=404, detail="Video generation not found.")
    return generation



@router.get("/video-provider/status")
def video_provider_status(
    user: User = Depends(get_current_user),
):
    """Report whether the self-hosted ComfyUI service can be reached."""
    return ComfyUIClient().health()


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
    comfy_status = ComfyUIClient().health()
    if not comfy_status.get("available"):
        raise HTTPException(
            status_code=503,
            detail=(
                "Local ComfyUI is not reachable from the backend/worker. "
                "Start ComfyUI and set COMFYUI_URL to a reachable address. "
                f"Details: {comfy_status.get('error', 'unknown error')}"
            ),
        )

    project = db.query(Project).filter(
        Project.id == project_id, Project.user_id == user.id
    ).first()
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found.")
    if project.aspect_ratio not in ("16:9", "9:16"):
        raise HTTPException(
            status_code=422,
            detail=(
                "The current Wan 2.2 TI2V 5B profile supports only 16:9 landscape "
                "and 9:16 portrait. Change the project aspect ratio before generating."
            ),
        )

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
        schedule = build_scene_schedule(float(duration), payload.scene_duration_seconds)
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
        provider="comfyui_local",
        model_id="wan2.2-ti2v-5b",
        status="queued",
        resolution=payload.resolution,
        scene_duration_seconds=payload.scene_duration_seconds,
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
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    comfy_status = ComfyUIClient().health()
    if not comfy_status.get("available"):
        raise HTTPException(
            status_code=503,
            detail="Local ComfyUI is not reachable from the backend/worker.",
        )

    generation = _get_owned_generation(db, user, generation_id)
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



@router.get("/video-renders/{render_id}/playback-url")
def create_render_playback_url(
    render_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    render = db.query(VideoRender).filter(
        VideoRender.id == render_id,
        VideoRender.user_id == user.id,
        VideoRender.status == "completed",
        VideoRender.output_asset_id.is_not(None),
    ).first()
    if render is None:
        raise HTTPException(status_code=404, detail="Completed video render not found.")

    expires = datetime.now(timezone.utc) + timedelta(minutes=5)
    token = jwt.encode(
        {
            "sub": user.id,
            "scope": "video_stream",
            "render_id": render.id,
            "asset_id": render.output_asset_id,
            "exp": expires,
        },
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm,
    )
    return {
        "stream_path": (
            f"video-renders/{render.id}/stream?token={quote(token, safe='')}"
        ),
        "expires_in": 300,
    }


@router.get("/video-renders/{render_id}/stream")
def stream_final_render(
    render_id: str,
    token: str,
    db: Session = Depends(get_db),
):
    try:
        claims = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm],
            options={"require": ["sub", "scope", "render_id", "asset_id", "exp"]},
        )
    except InvalidTokenError as exc:
        raise HTTPException(status_code=401, detail="Playback link is invalid or expired.") from exc

    if claims.get("scope") != "video_stream" or claims.get("render_id") != render_id:
        raise HTTPException(status_code=403, detail="Playback link is not valid for this video.")

    render = db.query(VideoRender).filter(
        VideoRender.id == render_id,
        VideoRender.user_id == claims.get("sub"),
        VideoRender.output_asset_id == claims.get("asset_id"),
        VideoRender.status == "completed",
    ).first()
    if render is None:
        raise HTTPException(status_code=404, detail="Video render is no longer available.")

    asset = db.query(MediaAsset).filter(
        MediaAsset.id == render.output_asset_id,
        MediaAsset.user_id == render.user_id,
        MediaAsset.project_id == render.project_id,
        MediaAsset.purpose == "final_video",
    ).first()
    if asset is None:
        raise HTTPException(status_code=404, detail="Final MP4 file was not found.")

    try:
        target, is_remote = ObjectStorage().download_target(asset.storage_key)
    except FileNotFoundError as exc:
        raise HTTPException(status_code=404, detail="Final MP4 file was not found.") from exc
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Final video storage is unavailable.") from exc

    if is_remote:
        return RedirectResponse(target, status_code=307)
    return FileResponse(
        target,
        media_type="video/mp4",
        filename=asset.original_filename,
        headers={"Cache-Control": "private, no-store"},
    )


@router.post(
    "/video-generations/{generation_id}/renders",
    response_model=VideoRenderOut,
    status_code=202,
)
def create_final_render(
    generation_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    generation = _get_owned_generation(db, user, generation_id)
    if generation.status != "completed":
        raise HTTPException(
            status_code=409,
            detail="All AI scenes must finish before creating the final video.",
        )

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
        raise HTTPException(
            status_code=409,
            detail="One or more AI scenes are not ready for final rendering.",
        )

    project = db.query(Project).filter(
        Project.id == generation.project_id,
        Project.user_id == user.id,
    ).first()
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found.")
    if project.aspect_ratio not in ("16:9", "9:16"):
        raise HTTPException(
            status_code=422,
            detail="Final rendering supports only 16:9 and 9:16 project ratios.",
        )

    render = VideoRender(
        generation_id=generation.id,
        user_id=user.id,
        project_id=project.id,
        status="queued",
        resolution="720p",
        aspect_ratio=project.aspect_ratio,
        fps=max(1, min(int(project.fps), 60)),
        total_duration_seconds=generation.total_duration_seconds,
    )
    db.add(render)
    db.commit()
    db.refresh(render)

    try:
        task = render_final_video.delay(render.id)
        render.task_id = task.id
        db.commit()
        db.refresh(render)
    except Exception as exc:
        render.status = "failed"
        render.error_message = "Final render worker could not be reached."
        db.commit()
        raise HTTPException(
            status_code=503,
            detail="Final render worker is unavailable. Please retry later.",
        ) from exc

    return _serialize_render(render)


@router.get(
    "/video-generations/{generation_id}/renders",
    response_model=list[VideoRenderOut],
)
def list_final_renders(
    generation_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    generation = _get_owned_generation(db, user, generation_id)
    renders = (
        db.query(VideoRender)
        .filter(
            VideoRender.generation_id == generation.id,
            VideoRender.user_id == user.id,
        )
        .order_by(VideoRender.created_at.desc())
        .all()
    )
    return [_serialize_render(render) for render in renders]


@router.get(
    "/video-renders/{render_id}",
    response_model=VideoRenderOut,
)
def get_final_render(
    render_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    render = db.query(VideoRender).filter(
        VideoRender.id == render_id,
        VideoRender.user_id == user.id,
    ).first()
    if render is None:
        raise HTTPException(status_code=404, detail="Final render not found.")
    return _serialize_render(render)

