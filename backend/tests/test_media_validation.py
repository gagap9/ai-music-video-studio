import pytest

from app.services.media_validation import (
    validate_file_signature,
    validate_media_upload,
)


def _validate(**overrides):
    values = {
        "purpose": "music_track",
        "filename": "demo-track.mp3",
        "content_type": "audio/mpeg",
        "size_bytes": 1024,
        "max_audio_bytes": 10_000,
        "max_image_bytes": 1_000,
    }
    values.update(overrides)
    return validate_media_upload(**values)


def test_accepts_mp3_audio():
    assert _validate() == ".mp3"


def test_rejects_wrong_extension_for_audio():
    with pytest.raises(ValueError, match="extension"):
        _validate(filename="demo.wav", content_type="audio/wav")


def test_rejects_oversized_character_reference():
    with pytest.raises(ValueError, match="upload limit"):
        _validate(
            purpose="character_reference",
            filename="portrait.png",
            content_type="image/png",
            size_bytes=2_000,
        )


def test_rejects_path_traversal_style_filename_without_allowed_extension():
    with pytest.raises(ValueError):
        _validate(
            purpose="character_reference",
            filename="../../private.txt",
            content_type="text/plain",
            size_bytes=10,
        )


def test_accepts_mp3_id3_signature():
    validate_file_signature(
        purpose="music_track",
        extension=".mp3",
        header=b"ID3\x04\x00\x00\x00\x00\x00\x00",
    )


def test_rejects_fake_mp3_with_text_header():
    with pytest.raises(ValueError, match="MP3 signature"):
        validate_file_signature(
            purpose="music_track",
            extension=".mp3",
            header=b"not really mp3",
        )


def test_accepts_png_signature():
    validate_file_signature(
        purpose="character_reference",
        extension=".png",
        header=b"\x89PNG\r\n\x1a\n" + b"data",
    )


def test_rejects_fake_jpeg():
    with pytest.raises(ValueError, match="image signature"):
        validate_file_signature(
            purpose="character_reference",
            extension=".jpg",
            header=b"plain text is not an image",
        )
