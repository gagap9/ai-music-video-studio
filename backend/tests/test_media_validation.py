import pytest

from app.services.media_validation import validate_media_upload


def test_accepts_mp3_audio():
    extension = validate_media_upload(
        purpose="music_track",
        filename="demo-track.mp3",
        content_type="audio/mpeg",
        size_bytes=1024,
        max_audio_bytes=10_000,
        max_image_bytes=1_000,
    )
    assert extension == ".mp3"


def test_rejects_wrong_extension_for_audio():
    with pytest.raises(ValueError, match="extension"):
        validate_media_upload(
            purpose="music_track",
            filename="demo.wav",
            content_type="audio/wav",
            size_bytes=1024,
            max_audio_bytes=10_000,
            max_image_bytes=1_000,
        )


def test_rejects_oversized_character_reference():
    with pytest.raises(ValueError, match="upload limit"):
        validate_media_upload(
            purpose="character_reference",
            filename="portrait.png",
            content_type="image/png",
            size_bytes=2_000,
            max_audio_bytes=10_000,
            max_image_bytes=1_000,
        )


def test_rejects_path_traversal_style_filename_without_allowed_extension():
    with pytest.raises(ValueError):
        validate_media_upload(
            purpose="character_reference",
            filename="../../private.txt",
            content_type="text/plain",
            size_bytes=10,
            max_audio_bytes=10_000,
            max_image_bytes=1_000,
        )
