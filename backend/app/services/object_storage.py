import shutil
import tempfile
from pathlib import Path
from typing import BinaryIO

from app.core.config import settings


class ObjectStorage:
    """Local storage for development and S3-compatible storage for cloud deployment."""

    def __init__(self) -> None:
        self.backend = settings.storage_backend.lower()

    def _root(self) -> Path:
        root = Path(settings.media_root).expanduser().resolve()
        root.mkdir(parents=True, exist_ok=True)
        return root

    def _local_path(self, key: str) -> Path:
        root = self._root()
        target = (root / key).resolve()
        try:
            target.relative_to(root)
        except ValueError as exc:
            raise ValueError("Invalid object storage key.") from exc
        return target

    def _s3_client(self):
        if not settings.s3_bucket:
            raise RuntimeError("S3_BUCKET must be configured for S3 storage.")
        if not settings.s3_access_key_id or not settings.s3_secret_access_key:
            raise RuntimeError("S3 credentials are not configured.")
        import boto3

        return boto3.client(
            "s3",
            endpoint_url=settings.s3_endpoint_url or None,
            aws_access_key_id=settings.s3_access_key_id,
            aws_secret_access_key=settings.s3_secret_access_key,
            region_name=settings.s3_region,
        )

    def save(self, source: BinaryIO, key: str, content_type: str) -> None:
        source.seek(0)
        if self.backend == "local":
            target = self._local_path(key)
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open("wb") as destination:
                shutil.copyfileobj(source, destination)
            source.seek(0)
            return

        if self.backend == "s3":
            self._s3_client().upload_fileobj(
                source,
                settings.s3_bucket,
                key,
                ExtraArgs={"ContentType": content_type},
            )
            source.seek(0)
            return

        raise RuntimeError(f"Unsupported storage backend: {self.backend}")

    def delete(self, key: str) -> None:
        if self.backend == "local":
            target = self._local_path(key)
            target.unlink(missing_ok=True)
            return
        if self.backend == "s3":
            self._s3_client().delete_object(Bucket=settings.s3_bucket, Key=key)
            return
        raise RuntimeError(f"Unsupported storage backend: {self.backend}")

    def download_target(self, key: str) -> tuple[str, bool]:
        """Return (path_or_url, is_remote_url)."""
        if self.backend == "local":
            target = self._local_path(key)
            if not target.is_file():
                raise FileNotFoundError("Stored media file was not found.")
            return str(target), False
        if self.backend == "s3":
            url = self._s3_client().generate_presigned_url(
                "get_object",
                Params={"Bucket": settings.s3_bucket, "Key": key},
                ExpiresIn=settings.s3_url_expiry_seconds,
            )
            return url, True
        raise RuntimeError(f"Unsupported storage backend: {self.backend}")

    def materialize(self, key: str) -> tuple[str, bool]:
        """Return a local path and whether it is a temporary download."""
        if self.backend == "local":
            target = self._local_path(key)
            if not target.is_file():
                raise FileNotFoundError("Stored media file was not found.")
            return str(target), False
        if self.backend == "s3":
            client = self._s3_client()
            suffix = Path(key).suffix or ".bin"
            handle = tempfile.NamedTemporaryFile(
                prefix="media-download-",
                suffix=suffix,
                delete=False,
            )
            try:
                with handle:
                    client.download_fileobj(settings.s3_bucket, key, handle)
                return handle.name, True
            except Exception:
                Path(handle.name).unlink(missing_ok=True)
                raise
        raise RuntimeError(f"Unsupported storage backend: {self.backend}")
