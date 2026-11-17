import base64

import pytest

from app.services.alibaba_video import build_alibaba_submit_payload


def test_alibaba_payload_embeds_reference_image_and_uses_selected_resolution(tmp_path):
    image = tmp_path / "reference.jpg"
    image.write_bytes(b"fake-jpeg-bytes")

    payload = build_alibaba_submit_payload(
        image_path=str(image),
        prompt="A guitarist performing on stage",
        resolution="480p",
        model_id="wan2.2-i2v-flash",
        negative_prompt="blurry, deformed hands",
    )

    assert payload["model"] == "wan2.2-i2v-flash"
    assert payload["parameters"]["resolution"] == "480P"
    assert payload["parameters"]["watermark"] is False
    image_data = payload["input"]["img_url"]
    assert image_data.startswith("data:image/jpeg;base64,")
    encoded = image_data.split(",", maxsplit=1)[1]
    assert base64.b64decode(encoded) == b"fake-jpeg-bytes"


def test_alibaba_payload_rejects_unsupported_resolution(tmp_path):
    image = tmp_path / "reference.jpg"
    image.write_bytes(b"fake-jpeg-bytes")

    with pytest.raises(ValueError, match="480p or 720p"):
        build_alibaba_submit_payload(
            image_path=str(image),
            prompt="A guitarist performing on stage",
            resolution="1080p",
            model_id="wan2.2-i2v-flash",
            negative_prompt="",
        )


def test_alibaba_payload_rejects_large_reference_image(tmp_path):
    image = tmp_path / "reference.jpg"
    image.write_bytes(b"x" * (10 * 1024 * 1024 + 1))

    with pytest.raises(RuntimeError, match="up to 10 MB"):
        build_alibaba_submit_payload(
            image_path=str(image),
            prompt="A guitarist performing on stage",
            resolution="720p",
            model_id="wan2.2-i2v-flash",
            negative_prompt="",
        )
