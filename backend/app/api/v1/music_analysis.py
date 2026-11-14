from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.dependencies import get_current_user
from app.models.media import MediaAsset, MusicAnalysis
from app.models.project import Project
from app.models.user import User
from app.schemas import MusicAnalysisCreate, MusicAnalysisOut
from app.tasks.music_analysis import analyze_audio

router = APIRouter(tags=["Music Analysis"])


def serialize_analysis(item: MusicAnalysis) -> MusicAnalysisOut:
    return MusicAnalysisOut(
        id=item.id,
        project_id=item.project_id,
        asset_id=item.asset_id,
        status=item.status,
        result_json=item.result_json,
        error_message=item.error_message,
        created_at=item.created_at,
        updated_at=item.updated_at,
    )


@router.post(
    "/projects/{project_id}/music-analyses",
    response_model=MusicAnalysisOut,
    status_code=202,
)
def start_music_analysis(
    project_id: str,
    payload: MusicAnalysisCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    project = db.query(Project).filter(
        Project.id == project_id, Project.user_id == user.id
    ).first()
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found.")

    asset = db.query(MediaAsset).filter(
        MediaAsset.id == payload.asset_id,
        MediaAsset.user_id == user.id,
        MediaAsset.project_id == project.id,
        MediaAsset.purpose == "music_track",
    ).first()
    if asset is None:
        raise HTTPException(status_code=404, detail="Project audio track not found.")

    item = MusicAnalysis(
        user_id=user.id,
        project_id=project.id,
        asset_id=asset.id,
        status="queued",
    )
    db.add(item)
    db.commit()
    db.refresh(item)

    try:
        task = analyze_audio.delay(item.id)
        item.task_id = task.id
        db.commit()
        db.refresh(item)
    except Exception as exc:
        item.status = "failed"
        item.error_message = "Analysis worker could not be reached."
        db.commit()
        raise HTTPException(
            status_code=503,
            detail="Analysis worker is unavailable. Please retry later.",
        ) from exc

    return serialize_analysis(item)


@router.get(
    "/projects/{project_id}/music-analyses",
    response_model=list[MusicAnalysisOut],
)
def list_music_analyses(
    project_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    project = db.query(Project).filter(
        Project.id == project_id, Project.user_id == user.id
    ).first()
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found.")

    items = (
        db.query(MusicAnalysis)
        .filter(
            MusicAnalysis.project_id == project_id,
            MusicAnalysis.user_id == user.id,
        )
        .order_by(MusicAnalysis.created_at.desc())
        .all()
    )
    return [serialize_analysis(item) for item in items]


@router.get("/music-analyses/{analysis_id}", response_model=MusicAnalysisOut)
def get_music_analysis(
    analysis_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    item = db.query(MusicAnalysis).filter(
        MusicAnalysis.id == analysis_id,
        MusicAnalysis.user_id == user.id,
    ).first()
    if item is None:
        raise HTTPException(status_code=404, detail="Music analysis not found.")
    return serialize_analysis(item)
