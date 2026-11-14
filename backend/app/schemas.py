from datetime import datetime
from typing import Literal

from pydantic import BaseModel, EmailStr, Field


class UserCreate(BaseModel):
    email: EmailStr
    password: str = Field(min_length=10, max_length=128)


class UserOut(BaseModel):
    id: str
    email: EmailStr
    is_active: bool
    model_config = {"from_attributes": True}


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"


class ProjectCreate(BaseModel):
    title: str = Field(min_length=1, max_length=160)
    concept_prompt: str | None = None
    resolution: Literal["480p", "720p", "1080p", "1440p", "2160p"] = "720p"
    aspect_ratio: Literal["16:9", "9:16", "1:1", "4:5", "21:9"] = "16:9"
    fps: Literal[24, 25, 30, 60] = 30
    band_id: str | None = None


class ProjectUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=160)
    concept_prompt: str | None = None
    resolution: Literal["480p", "720p", "1080p", "1440p", "2160p"] | None = None
    aspect_ratio: Literal["16:9", "9:16", "1:1", "4:5", "21:9"] | None = None
    fps: Literal[24, 25, 30, 60] | None = None


class ProjectOut(BaseModel):
    id: str
    title: str
    concept_prompt: str | None
    status: str
    resolution: str
    aspect_ratio: str
    fps: int
    band_id: str | None
    model_config = {"from_attributes": True}


class BandCreate(BaseModel):
    name: str = Field(min_length=1, max_length=160)
    description: str | None = None


class CharacterCreate(BaseModel):
    name: str = Field(min_length=1, max_length=160)
    instrument: str = Field(min_length=1, max_length=80)
    appearance_description: str | None = None


class AssetOut(BaseModel):
    id: str
    purpose: str
    original_filename: str
    content_type: str
    size_bytes: int
    project_id: str | None
    character_id: str | None
    created_at: datetime
    download_path: str


class MusicAnalysisCreate(BaseModel):
    asset_id: str


class MusicAnalysisOut(BaseModel):
    id: str
    project_id: str
    asset_id: str
    status: str
    result_json: dict | None
    error_message: str | None
    created_at: datetime
    updated_at: datetime
