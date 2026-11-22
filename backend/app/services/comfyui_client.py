import copy
import json
import logging
import time
import uuid
from pathlib import Path
from typing import Any

import httpx

from app.core.config import settings

logger = logging.getLogger(__name__)


class ComfyUIError(RuntimeError):
    pass


class ComfyUIClient:
    """HTTP client for a self-hosted ComfyUI instance (no paid provider API)."""

    def __init__(self, base_url: str | None = None) -> None:
        self.base_url = (base_url or settings.comfyui_url).rstrip("/")
        self.timeout = httpx.Timeout(connect=15.0, read=300.0, write=300.0, pool=30.0)

    def health(self) -> dict[str, Any]:
        try:
            response = httpx.get(
                f"{self.base_url}/system_stats",
                timeout=httpx.Timeout(15.0),
            )
            response.raise_for_status()
            payload = response.json()
            return {
                "available": True,
                "url": self.base_url,
                "system": payload.get("system", {}),
                "devices": payload.get("devices", []),
            }
        except (httpx.HTTPError, ValueError) as exc:
            return {
                "available": False,
                "url": self.base_url,
                "error": str(exc)[:500],
            }

    def _workflow(
        self,
        image_name: str,
        prompt: str,
        seed: int,
        aspect_ratio: str,
    ) -> dict[str, Any]:
        dimensions = {
            "16:9": (1280, 704),
            "9:16": (704, 1280),
        }
        if aspect_ratio not in dimensions:
            raise ComfyUIError(
                "Wan 2.2 TI2V 5B currently supports the configured 16:9 and 9:16 "
                "720p profiles. Change the project aspect ratio to one of these."
            )

        template_path = Path(settings.comfyui_workflow_path)
        if not template_path.is_file():
            raise ComfyUIError(
                f"ComfyUI API workflow file was not found: {template_path}"
            )
        try:
            workflow = json.loads(template_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise ComfyUIError("The ComfyUI workflow JSON is invalid.") from exc

        required_nodes = {"3", "6", "55", "56", "58"}
        if not required_nodes.issubset(workflow):
            raise ComfyUIError(
                "The ComfyUI workflow is missing required node IDs (3, 6, 55, 56, 58). "
                "Use the bundled Wan 2.2 TI2V 5B API workflow."
            )

        width, height = dimensions[aspect_ratio]
        workflow["55"]["inputs"]["width"] = width
        workflow["55"]["inputs"]["height"] = height
        workflow["56"]["inputs"]["image"] = image_name
        workflow["6"]["inputs"]["text"] = prompt
        workflow["3"]["inputs"]["seed"] = seed
        workflow["58"]["inputs"]["filename_prefix"] = (
            f"ai_music_video/{uuid.uuid4().hex}"
        )
        return workflow

    def upload_image(self, image_path: str) -> str:
        path = Path(image_path)
        if not path.is_file():
            raise ComfyUIError("The character reference image is missing.")

        try:
            with path.open("rb") as image_file:
                response = httpx.post(
                    f"{self.base_url}/upload/image",
                    files={"image": (path.name, image_file, "application/octet-stream")},
                    data={"type": "input", "overwrite": "true"},
                    timeout=self.timeout,
                )
            response.raise_for_status()
            result = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ComfyUIError(f"ComfyUI could not receive the reference image: {exc}") from exc

        name = result.get("name")
        if not name:
            raise ComfyUIError("ComfyUI upload response did not include an image name.")
        return str(name)

    def submit(self, workflow: dict[str, Any]) -> str:
        try:
            response = httpx.post(
                f"{self.base_url}/prompt",
                json={"prompt": workflow, "client_id": str(uuid.uuid4())},
                timeout=self.timeout,
            )
            response.raise_for_status()
            payload = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ComfyUIError(f"Could not submit workflow to ComfyUI: {exc}") from exc

        prompt_id = payload.get("prompt_id")
        if not prompt_id:
            error = payload.get("error") or payload.get("node_errors") or payload
            raise ComfyUIError(f"ComfyUI rejected the workflow: {str(error)[:1500]}")
        return str(prompt_id)

    @staticmethod
    def _find_video_metadata(history_item: dict[str, Any]) -> dict[str, str] | None:
        outputs = history_item.get("outputs") or {}
        for node_output in outputs.values():
            if not isinstance(node_output, dict):
                continue
            for key in ("videos", "gifs"):
                items = node_output.get(key)
                if not isinstance(items, list):
                    continue
                for item in items:
                    if isinstance(item, dict) and item.get("filename"):
                        return {
                            "filename": str(item["filename"]),
                            "subfolder": str(item.get("subfolder") or ""),
                            "type": str(item.get("type") or "output"),
                        }
        return None

    def wait_for_video(self, prompt_id: str) -> dict[str, str]:
        deadline = time.monotonic() + settings.comfyui_job_timeout_seconds
        while time.monotonic() < deadline:
            try:
                response = httpx.get(
                    f"{self.base_url}/history/{prompt_id}",
                    timeout=httpx.Timeout(30.0),
                )
                response.raise_for_status()
                history = response.json()
            except (httpx.HTTPError, ValueError) as exc:
                raise ComfyUIError(f"Could not read ComfyUI job status: {exc}") from exc

            item = history.get(prompt_id) if isinstance(history, dict) else None
            if isinstance(item, dict):
                status = item.get("status") or {}
                status_message = status.get("status_str")
                if status_message == "error":
                    messages = status.get("messages") or []
                    raise ComfyUIError(
                        f"ComfyUI generation failed: {str(messages)[:1500]}"
                    )
                metadata = self._find_video_metadata(item)
                if metadata:
                    return metadata

            time.sleep(settings.comfyui_poll_interval_seconds)

        raise ComfyUIError(
            "ComfyUI generation timed out. The job may still be running in ComfyUI."
        )

    def download_video(self, metadata: dict[str, str], destination: str) -> int:
        total = 0
        limit = settings.max_generated_video_mb * 1024 * 1024
        params = {
            "filename": metadata["filename"],
            "subfolder": metadata.get("subfolder", ""),
            "type": metadata.get("type", "output"),
        }
        try:
            with httpx.stream(
                "GET",
                f"{self.base_url}/view",
                params=params,
                timeout=self.timeout,
            ) as response:
                response.raise_for_status()
                content_type = response.headers.get("content-type", "").lower()
                if content_type and "video/" not in content_type and "application/octet-stream" not in content_type:
                    raise ComfyUIError("ComfyUI returned a non-video output file.")
                with open(destination, "wb") as output:
                    for chunk in response.iter_bytes():
                        total += len(chunk)
                        if total > limit:
                            raise ComfyUIError(
                                "Generated clip exceeds MAX_GENERATED_VIDEO_MB."
                            )
                        output.write(chunk)
        except (httpx.HTTPError, OSError) as exc:
            Path(destination).unlink(missing_ok=True)
            raise ComfyUIError(f"Could not download the generated ComfyUI clip: {exc}") from exc

        if total == 0:
            Path(destination).unlink(missing_ok=True)
            raise ComfyUIError("ComfyUI returned an empty video file.")
        return total

    def generate_image_to_video(
        self,
        *,
        image_path: str,
        prompt: str,
        seed: int,
        aspect_ratio: str,
        destination: str,
    ) -> int:
        image_name = self.upload_image(image_path)
        workflow = self._workflow(image_name, prompt, seed, aspect_ratio)
        prompt_id = self.submit(copy.deepcopy(workflow))
        metadata = self.wait_for_video(prompt_id)
        return self.download_video(metadata, destination)
