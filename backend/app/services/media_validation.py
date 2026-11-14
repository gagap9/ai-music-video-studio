from pathlib import PurePosixPath


RULES = {
    "music_track": {
        ".mp3": {"audio/mpeg", "audio/mp3", "audio/x-mpeg", "application/octet-stream"},
    },
    "character_reference": {
        ".jpg": {"image/jpeg", "image/jpg", "application/octet-stream"},
        ".jpeg": {"image/jpeg", "image/jpg", "application/octet-stream"},
        ".png": {"image/png", "application/octet-stream"},
        ".webp": {"image/webp", "application/octet-stream"},
    },
}


def validate_media_upload(
    *,
    purpose: str,
    filename: str,
    content_type: str | None,
    size_bytes: int,
    max_audio_bytes: int,
    max_image_bytes: int,
) -> str:
    safe_name = filename.replace("\\", "/").split("/")[-1].strip()
    extension = PurePosixPath(safe_name).suffix.lower()

    if purpose not in RULES:
        raise ValueError("Unsupported asset purpose.")
    if not safe_name or extension not in RULES[purpose]:
        raise ValueError("File extension is not allowed for this asset type.")
    if size_bytes <= 0:
        raise ValueError("The uploaded file is empty.")

    allowed_types = RULES[purpose][extension]
    normalized_type = (content_type or "application/octet-stream").lower()
    if normalized_type not in allowed_types:
        raise ValueError("File content type does not match the selected asset type.")

    limit = max_audio_bytes if purpose == "music_track" else max_image_bytes
    if size_bytes > limit:
        limit_mb = limit // (1024 * 1024)
        raise ValueError(f"File exceeds the {limit_mb} MB upload limit.")

    return extension


def validate_file_signature(*, purpose: str, extension: str, header: bytes) -> None:
    """Reject files whose leading bytes do not match their declared media type."""
    if purpose == "music_track":
        is_id3 = header.startswith(b"ID3")
        is_mpeg_frame = (
            len(header) >= 2
            and header[0] == 0xFF
            and (header[1] & 0xE0) == 0xE0
        )
        if extension != ".mp3" or not (is_id3 or is_mpeg_frame):
            raise ValueError("The uploaded file does not have a valid MP3 signature.")
        return

    signatures = {
        ".jpg": lambda value: value.startswith(b"\xff\xd8\xff"),
        ".jpeg": lambda value: value.startswith(b"\xff\xd8\xff"),
        ".png": lambda value: value.startswith(b"\x89PNG\r\n\x1a\n"),
        ".webp": lambda value: (
            len(value) >= 12 and value[:4] == b"RIFF" and value[8:12] == b"WEBP"
        ),
    }
    matcher = signatures.get(extension)
    if purpose != "character_reference" or matcher is None or not matcher(header):
        raise ValueError("The uploaded file does not have a valid image signature.")
