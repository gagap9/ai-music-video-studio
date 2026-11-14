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
