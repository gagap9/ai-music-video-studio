from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session
from app.core.database import get_db
from app.dependencies import get_current_user
from app.models.user import User
from app.models.band import Band, Character
from app.schemas import BandCreate, CharacterCreate

router = APIRouter(prefix="/bands", tags=["Bands & Characters"])

@router.get("")
def list_bands(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    return db.query(Band).filter(Band.user_id == user.id).all()

@router.post("", status_code=201)
def create_band(payload: BandCreate, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    band = Band(user_id=user.id, **payload.model_dump())
    db.add(band)
    db.commit()
    db.refresh(band)
    return band

@router.post("/{band_id}/characters", status_code=201)
def add_character(band_id: str, payload: CharacterCreate, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    band = db.query(Band).filter(Band.id == band_id, Band.user_id == user.id).first()
    if band is None:
        raise HTTPException(status_code=404, detail="Band not found")
    character = Character(band_id=band.id, **payload.model_dump())
    db.add(character)
    db.commit()
    db.refresh(character)
    return character

@router.get("/{band_id}/characters")
def list_characters(band_id: str, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    band = db.query(Band).filter(Band.id == band_id, Band.user_id == user.id).first()
    if band is None:
        raise HTTPException(status_code=404, detail="Band not found")
    return band.characters
