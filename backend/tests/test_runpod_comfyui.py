import json
from pathlib import Path

import pytest

from app.services.runpod_comfyui import (
    RunPodComfyUI,
    _find_video_output,
    _resolution_dimensions,
    build_comfyui_api_workflow,
)


def _workflow():
    return {
        "56": {
            "class_type": "LoadImage",
            "inputs": {"image": "{{IMAGE_FILENAME}}"},
        },
        "6": {
            "class_type": "CLIPTextEncode",
            "inputs": {"text": "{{PROMPT}}", "clip": ["38", 0]},
        },
        "7": {
            "class_type": "CLIPTextEncode",
            "inputs": {"text": "{{NEGATIVE_PROMPT}}", "clip": ["38", 0]},
        },
        "55": {
            "class_type": "Wan22ImageToVideoLatent",
            "inputs": {
                "width": 832,
                "height": 480,
                "length": 121,
                "vae": ["39", 0],
                "start_image": ["56", 0],
            },
        },
        "3": {
            "class_type": "KSampler",
            "inputs": {"seed": 0, "latent_image": ["55", 0]},
        },
        "57": {
            "class_type": "CreateVideo",
            "inputs": {"images": ["8", 0], "fps": 24},
        },
        "58": {
            "class_type": "SaveVideo",
            "inputs": {"filename_prefix": "video/test", "video": ["57", 0]},
        },
    }


def test_build_workflow_injects_image_prompt_dimensions_seed_and_fps():
    workflow = build_comfyui_api_workflow(
        _workflow(),
        image_filename="reference.png",
        prompt="Dara performs a guitar solo on stage",
        negative_prompt="blurry, malformed hands",
        width=832,
        height=480,
        frames=121,
        fps=24,
        seed=987654,
        positive_prompt_node_id="6",
        negative_prompt_node_id="7",
        video_node_id="55",
        sampler_node_id="3",
        create_video_node_id="57",
    )

    assert workflow["56"]["inputs"]["image"] == "reference.png"
    assert workflow["6"]["inputs"]["text"] == "Dara performs a guitar solo on stage"
    assert workflow["7"]["inputs"]["text"] == "blurry, malformed hands"
    assert workflow["55"]["inputs"]["width"] == 832
    assert workflow["55"]["inputs"]["height"] == 480
    assert workflow["55"]["inputs"]["length"] == 121
    assert workflow["3"]["inputs"]["seed"] == 987654
    assert workflow["57"]["inputs"]["fps"] == 24


def test_build_workflow_rejects_missing_image_input():
    workflow = _workflow()
    del workflow["56"]
    with pytest.raises(ValueError, match="IMAGE_FILENAME"):
        build_comfyui_api_workflow(
            workflow,
            image_filename="reference.png",
            prompt="A band performs",
            negative_prompt="blurry",
            width=832,
            height=480,
            frames=121,
            fps=24,
            seed=1,
            positive_prompt_node_id="6",
            negative_prompt_node_id="7",
            video_node_id="55",
        )


def test_build_workflow_rejects_unresolved_placeholders():
    workflow = _workflow()
    workflow["6"]["inputs"]["text"] = "{{PROMPT}} {{UNKNOWN}}"
    with pytest.raises(ValueError, match="unresolved placeholders"):
        build_comfyui_api_workflow(
            workflow,
            image_filename="reference.png",
            prompt="A band performs",
            negative_prompt="blurry",
            width=832,
            height=480,
            frames=121,
            fps=24,
            seed=1,
            positive_prompt_node_id="6",
            negative_prompt_node_id="7",
            video_node_id="55",
        )


def test_find_video_output_returns_mp4_artifact():
    result = _find_video_output(
        {
            "outputs": {
                "58": {
                    "videos": [
                        {
                            "filename": "ai_music_video_00001.mp4",
                            "subfolder": "video",
                            "type": "output",
                        }
                    ]
                }
            }
        }
    )
    assert result == {
        "filename": "ai_music_video_00001.mp4",
        "subfolder": "video",
        "type": "output",
    }


def test_resolution_mapping_and_rejects_unsupported_size():
    assert _resolution_dimensions("480p") == (832, 480)
    assert _resolution_dimensions("720p") == (1280, 704)
    with pytest.raises(ValueError, match="480p or 720p"):
        _resolution_dimensions("1080p")


def test_bundled_wan22_api_workflow_is_ready_for_parameter_injection():
    workflow_path = (
        Path(__file__).resolve().parents[1]
        / "workflows"
        / "wan22_ti2v_5b_api.json"
    )
    template = json.loads(workflow_path.read_text(encoding="utf-8"))

    workflow = build_comfyui_api_workflow(
        template,
        image_filename="member-reference.png",
        prompt="A guitarist performing on a concert stage",
        negative_prompt="blurry, deformed hands",
        width=832,
        height=480,
        frames=121,
        fps=24,
        seed=42,
        positive_prompt_node_id="6",
        negative_prompt_node_id="7",
        video_node_id="55",
        sampler_node_id="3",
        create_video_node_id="57",
    )

    assert workflow["56"]["inputs"]["image"] == "member-reference.png"
    assert workflow["6"]["inputs"]["text"] == "A guitarist performing on a concert stage"
    assert workflow["7"]["inputs"]["text"] == "blurry, deformed hands"
    assert workflow["55"]["inputs"]["length"] == 121
    assert workflow["3"]["inputs"]["seed"] == 42
    assert workflow["57"]["inputs"]["fps"] == 24
    assert workflow["58"]["class_type"] == "SaveVideo"


def test_ssh_endpoint_uses_direct_runpod_tcp_mapping_when_available():
    endpoint = RunPodComfyUI._ssh_endpoint(
        {
            "ssh": {
                "direct": {
                    "host": "203.0.113.10",
                    "port": 22022,
                    "username": "root",
                }
            },
            "runtime": {
                "ports": [
                    {
                        "privatePort": 22,
                        "ip": "203.0.113.11",
                        "publicPort": 22023,
                    }
                ]
            },
        }
    )
    assert endpoint == ("203.0.113.10", 22022, "root")


def test_ssh_endpoint_supports_runtime_port_mapping_fallback():
    endpoint = RunPodComfyUI._ssh_endpoint(
        {
            "publicIp": "203.0.113.12",
            "runtime": {
                "ports": [
                    {
                        "privatePort": 22,
                        "ip": "203.0.113.12",
                        "publicPort": 32001,
                    }
                ]
            },
        }
    )
    assert endpoint == ("203.0.113.12", 32001, "root")


def test_ssh_endpoint_returns_none_when_tcp_port_is_not_ready():
    assert RunPodComfyUI._ssh_endpoint({"runtime": {"ports": []}}) is None
