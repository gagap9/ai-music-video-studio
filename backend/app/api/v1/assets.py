import uuid
from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse, RedirectResponse, Response
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.database import get_db
from app.dependencies import get_current_user
from app.models.band import Band, Character
from app.models.media import MediaAsset
from app.models.project import Project
from app.models.user import User
from app.models.video import VideoGeneration, VideoScene, VideoRender
from app.schemas import AssetOut
from app.services.media_validation import (
    validate_file_signature,
    validate_media_upload,
)
from app.services.object_storage import ObjectStorage

router = APIRouter(prefix="/assets", tags=["Media Assets"])


def serialize_asset(asset: MediaAsset) -> AssetOut:
    return AssetOut(
        id=asset.id,
        purpose=asset.purpose,
        original_filename=asset.original_filename,
        content_type=asset.content_type,
        size_bytes=asset.size_bytes,
        project_id=asset.project_id,
        character_id=asset.character_id,
        created_at=asset.created_at,
        download_path=f"/api/v1/assets/{asset.id}/download",
    )


@router.post("/upload", response_model=AssetOut, status_code=201)
def upload_asset(
    file: UploadFile = File(...),
    purpose: str = Form(...),
    project_id: str | None = Form(default=None),
    character_id: str | None = Form(default=None),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if purpose == "music_track":
        if not project_id or character_id:
            raise HTTPException(
                status_code=400,
                detail="A music track must belong to a project only.",
            )
        project = db.query(Project).filter(
            Project.id == project_id, Project.user_id == user.id
        ).first()
        if project is None:
            raise HTTPException(status_code=404, detail="Project not found.")
    elif purpose == "character_reference":
        if not character_id or project_id:
            raise HTTPException(
                status_code=400,
                detail="A character reference must belong to a character only.",
            )
        character = (
            db.query(Character)
            .join(Band, Character.band_id == Band.id)
            .filter(Character.id == character_id, Band.user_id == user.id)
            .first()
        )
        if character is None:
            raise HTTPException(status_code=404, detail="Character not found.")
    else:
        raise HTTPException(status_code=400, detail="Unsupported asset purpose.")

    file.file.seek(0, 2)
    size_bytes = file.file.tell()
    file.file.seek(0)

    try:
        extension = validate_media_upload(
            purpose=purpose,
            filename=file.filename or "",
            content_type=file.content_type,
            size_bytes=size_bytes,
            max_audio_bytes=settings.max_audio_upload_mb * 1024 * 1024,
            max_image_bytes=settings.max_image_upload_mb * 1024 * 1024,
        )
        header = file.file.read(16)
        file.file.seek(0)
        validate_file_signature(
            purpose=purpose,
            extension=extension,
            header=header,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    original_filename = (file.filename or "upload").replace("\\", "/").split("/")[-1]
    content_type = file.content_type or "application/octet-stream"
    storage_key = f"{user.id}/{purpose}/{uuid.uuid4().hex}{extension}"
    storage = ObjectStorage()

    try:
        storage.save(file.file, storage_key, content_type)
        asset = MediaAsset(
            user_id=user.id,
            project_id=project_id,
            character_id=character_id,
            purpose=purpose,
            original_filename=original_filename[:255],
            storage_key=storage_key,
            content_type=content_type,
            size_bytes=size_bytes,
        )
        db.add(asset)
        db.commit()
        db.refresh(asset)
        return serialize_asset(asset)
    except Exception as exc:
        db.rollback()
        try:
            storage.delete(storage_key)
        except Exception:
            pass
        raise HTTPException(
            status_code=500,
            detail="Media upload could not be saved.",
        ) from exc
    finally:
        file.file.close()


@router.get("", response_model=list[AssetOut])
def list_assets(
    project_id: str | None = Query(default=None),
    character_id: str | None = Query(default=None),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if bool(project_id) == bool(character_id):
        raise HTTPException(
            status_code=400,
            detail="Provide exactly one of project_id or character_id.",
        )
    query = db.query(MediaAsset).filter(MediaAsset.user_id == user.id)
    if project_id:
        query = query.filter(MediaAsset.project_id == project_id)
    if character_id:
        query = query.filter(MediaAsset.character_id == character_id)
    assets = query.order_by(MediaAsset.created_at.desc()).all()
    return [serialize_asset(asset) for asset in assets]


@router.get("/{asset_id}/download")
def download_asset(
    asset_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    asset = db.query(MediaAsset).filter(
        MediaAsset.id == asset_id, MediaAsset.user_id == user.id
    ).first()
    if asset is None:
        raise HTTPException(status_code=404, detail="Asset not found.")

    try:
        target, is_remote = ObjectStorage().download_target(asset.storage_key)
    except FileNotFoundError as exc:
        raise HTTPException(status_code=404, detail="Media file not found.") from exc
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Media storage unavailable.") from exc

    if is_remote:
        return RedirectResponse(target, status_code=307)
    return FileResponse(
        target,
        media_type=asset.content_type,
        filename=Path(asset.original_filename).name,
    )


@router.delete("/{asset_id}", status_code=204)
def delete_asset(
    asset_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    asset = db.query(MediaAsset).filter(
        MediaAsset.id == asset_id, MediaAsset.user_id == user.id
    ).first()
    if asset is None:
        raise HTTPException(status_code=404, detail="Asset not found.")

    # Preserve source audio while any generation record still references it.
    if asset.purpose == "music_track":
        referenced_generation = db.query(VideoGeneration.id).filter(
            VideoGeneration.music_asset_id == asset.id
        ).first()
        if referenced_generation:
            raise HTTPException(
                status_code=409,
                detail="This audio is referenced by a video generation and cannot be deleted.",
            )

    if asset.purpose == "final_video":
        referenced_render = db.query(VideoRender.id).filter(
            VideoRender.output_asset_id == asset.id
        ).first()
        if referenced_render:
            raise HTTPException(
                status_code=409,
                detail="This file is the output of a saved video render and cannot be deleted yet.",
            )

    # A reference image must remain available while a generation is still running.
    if asset.purpose == "character_reference":
        active_scene = (
            db.query(VideoScene.id)
            .join(VideoGeneration, VideoScene.generation_id == VideoGeneration.id)
            .filter(
                VideoScene.reference_asset_id == asset.id,
                VideoGeneration.status.in_(["queued", "processing"]),
            )
            .first()
        )
        if active_scene:
            raise HTTPException(
                status_code=409,
                detail="This character image is being used by an active video generation.",
            )

    try:
        ObjectStorage().delete(asset.storage_key)
        db.delete(asset)
        db.commit()
    except Exception as exc:
        db.rollback()
        raise HTTPException(status_code=503, detail="Media file could not be deleted.") from exc
    return Response(status_code=204)
