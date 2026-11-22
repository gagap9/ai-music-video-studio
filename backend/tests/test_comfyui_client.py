import json
import os
from pathlib import Path

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("JWT_SECRET_KEY", "test-only-secret-key")
os.environ.setdefault("REDIS_URL", "redis://localhost:6379/15")
os.environ.setdefault(
    "COMFYUI_WORKFLOW_PATH",
    str(Path(__file__).resolve().parents[1] / "app" / "workflows" / "wan2_2_5b_i2v_api.json"),
)

from app.services.comfyui_client import ComfyUIClient


def test_bundled_wan_workflow_is_valid_api_graph():
    workflow_path = Path(os.environ["COMFYUI_WORKFLOW_PATH"])
    workflow = json.loads(workflow_path.read_text(encoding="utf-8"))

    assert workflow["56"]["class_type"] == "LoadImage"
    assert workflow["6"]["class_type"] == "CLIPTextEncode"
    assert workflow["55"]["class_type"] == "Wan22ImageToVideoLatent"
    assert workflow["58"]["class_type"] == "SaveVideo"


def test_workflow_builder_injects_image_prompt_and_seed():
    client = ComfyUIClient(base_url="http://127.0.0.1:8188")
    workflow = client._workflow(
        image_name="reference.png",
        prompt="An Acehnese ethnic-rock band performs on stage.",
        seed=12345,
        aspect_ratio="16:9",
    )

    assert workflow["56"]["inputs"]["image"] == "reference.png"
    assert workflow["6"]["inputs"]["text"] == (
        "An Acehnese ethnic-rock band performs on stage."
    )
    assert workflow["3"]["inputs"]["seed"] == 12345
    assert workflow["58"]["inputs"]["filename_prefix"].startswith(
        "ai_music_video/"
    )


def test_workflow_builder_supports_native_portrait_profile():
    client = ComfyUIClient(base_url="http://127.0.0.1:8188")
    workflow = client._workflow(
        image_name="reference.png",
        prompt="Portrait video",
        seed=42,
        aspect_ratio="9:16",
    )
    assert workflow["55"]["inputs"]["width"] == 704
    assert workflow["55"]["inputs"]["height"] == 1280


def test_workflow_builder_rejects_unsupported_aspect_ratio():
    import pytest
    from app.services.comfyui_client import ComfyUIError

    client = ComfyUIClient(base_url="http://127.0.0.1:8188")
    with pytest.raises(ComfyUIError):
        client._workflow(
            image_name="reference.png",
            prompt="Square video",
            seed=42,
            aspect_ratio="1:1",
        )
