import os

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("JWT_SECRET_KEY", "test-only-secret-key")
os.environ.setdefault("REDIS_URL", "redis://localhost:6379/15")

from sqlalchemy import create_engine

from app.api.v1 import video_generations
from app.core.database import Base
from app.models import VideoGeneration, VideoScene


def test_video_generation_tables_create_on_sqlite():
    engine = create_engine("sqlite:///:memory:")
    Base.metadata.create_all(bind=engine)
    assert "video_generations" in Base.metadata.tables
    assert "video_scenes" in Base.metadata.tables
    assert video_generations.router.routes
    engine.dispose()


def test_video_generation_models_have_expected_tables():
    assert VideoGeneration.__tablename__ == "video_generations"
    assert VideoScene.__tablename__ == "video_scenes"
