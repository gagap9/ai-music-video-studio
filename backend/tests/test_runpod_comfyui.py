import pytest

from app.services.runpod_comfyui import (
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
    assert _resolution_dimensions("720p") == (1280, 720)
    with pytest.raises(ValueError, match="480p or 720p"):
        _resolution_dimensions("1080p")
