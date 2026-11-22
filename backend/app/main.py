from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import settings
from app.core.database import Base, engine
from app.models import (
    Band,
    Character,
    MediaAsset,
    MusicAnalysis,
    Project,
    User,
    VideoGeneration,
    VideoScene,
    VideoRender,
)
from app.api.v1 import (
    assets,
    auth,
    bands,
    health,
    music_analysis,
    projects,
    video_generations,
)

# Development convenience only. Use Alembic migrations for production.
Base.metadata.create_all(bind=engine)

app = FastAPI(title=settings.app_name, version="0.4.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # Restrict to approved app/web origins in production.
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router, prefix=settings.api_v1_prefix)
app.include_router(auth.router, prefix=settings.api_v1_prefix)
app.include_router(projects.router, prefix=settings.api_v1_prefix)
app.include_router(bands.router, prefix=settings.api_v1_prefix)
app.include_router(assets.router, prefix=settings.api_v1_prefix)
app.include_router(music_analysis.router, prefix=settings.api_v1_prefix)
app.include_router(video_generations.router, prefix=settings.api_v1_prefix)


@app.get("/")
def root():
    return {
        "name": settings.app_name,
        "version": "0.4.0",
        "docs": "/docs",
    }
