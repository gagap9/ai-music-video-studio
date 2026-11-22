import os

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("JWT_SECRET_KEY", "test-only-secret-key")
os.environ.setdefault("REDIS_URL", "redis://localhost:6379/15")

from sqlalchemy import create_engine

from app.core.database import Base
from app.services.video_render import build_filter_graph, render_dimensions
from app.models import VideoRender


def test_final_render_dimensions_for_landscape_and_portrait():
    assert render_dimensions("16:9") == (1280, 720)
    assert render_dimensions("9:16") == (720, 1280)


def test_final_render_rejects_unsupported_ratio():
    import pytest
    from app.services.video_render import VideoRenderError

    with pytest.raises(VideoRenderError):
        render_dimensions("1:1")


def test_filter_graph_trims_clips_and_mixes_original_audio():
    graph = build_filter_graph(
        [5.0, 3.4],
        width=1280,
        height=720,
        fps=30,
        audio_input_index=2,
        total_duration=8.4,
    )
    assert "[0:v:0]" in graph
    assert "trim=start=0:duration=5.000000" in graph
    assert "[1:v:0]" in graph
    assert "concat=n=2:v=1:a=0[vout]" in graph
    assert "[2:a:0]" in graph
    assert "atrim=duration=8.400000" in graph


def test_render_model_table_is_registered():
    engine = create_engine("sqlite:///:memory:")
    Base.metadata.create_all(bind=engine)
    assert "video_renders" in Base.metadata.tables
    engine.dispose()
