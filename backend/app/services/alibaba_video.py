"""Low-cost Alibaba Cloud Model Studio image-to-video adapter.

Wan 2.2 I2V Flash accepts one reference frame and emits a fixed five-second
silent clip. The project soundtrack is mixed later by the final renderer.
"""
import base64
import mimetypes
import time
from pathlib import Path
from typing import Any

import httpx


def build_alibaba_submit_payload(
    *,
    image_path: str,
    prompt: str,
    resolution: str,
    model_id: str,
    negative_prompt: str,
) -> dict[str, Any]:
    image = Path(image_path)
    if not image.is_file():
        raise RuntimeError("Character reference image is missing.")
    image_size = image.stat().st_size
    if image_size <= 0 or image_size > 10 * 1024 * 1024:
        raise RuntimeError("Alibaba Wan 2.2 accepts reference images up to 10 MB.")

    mime_type = mimetypes.guess_type(image.name)[0] or "image/jpeg"
    if mime_type not in {"image/jpeg", "image/png", "image/webp", "image/bmp"}:
        raise RuntimeError("Reference image must be JPEG, PNG, WEBP, or BMP.")
    if resolution.lower() not in {"480p", "720p"}:
        raise ValueError("Alibaba Wan 2.2 I2V Flash supports 480p or 720p.")

    encoded = base64.b64encode(image.read_bytes()).decode("ascii")
    return {
        "model": model_id,
        "input": {
            "prompt": prompt[:800],
            "negative_prompt": negative_prompt[:500],
            "img_url": f"data:{mime_type};base64,{encoded}",
        },
        "parameters": {
            "resolution": resolution.upper(),
            "prompt_extend": False,
            "watermark": False,
        },
    }


class AlibabaVideoProvider:
    def __init__(
        self,
        *,
        api_key: str,
        base_url: str,
        poll_interval_seconds: int = 15,
        max_wait_seconds: int = 1800,
    ) -> None:
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.poll_interval_seconds = max(3, poll_interval_seconds)
        self.max_wait_seconds = max(60, max_wait_seconds)

    def generate(
        self,
        *,
        image_path: str,
        prompt: str,
        resolution: str,
        model_id: str,
        negative_prompt: str,
    ) -> dict[str, Any]:
        payload = build_alibaba_submit_payload(
            image_path=image_path,
            prompt=prompt,
            resolution=resolution,
            model_id=model_id,
            negative_prompt=negative_prompt,
        )
        headers = {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json",
            "X-DashScope-Async": "enable",
        }
        submit_url = (
            f"{self.base_url}/services/aigc/video-generation/video-synthesis"
        )

        with httpx.Client(timeout=httpx.Timeout(90.0, connect=20.0)) as client:
            submitted = client.post(submit_url, headers=headers, json=payload)
            submitted.raise_for_status()
            submit_data = submitted.json()
            task_id = (submit_data.get("output") or {}).get("task_id")
            if not task_id:
                detail = submit_data.get("message") or submit_data.get("code")
                raise RuntimeError(
                    f"Alibaba Cloud did not return a task ID: {detail or 'unknown error'}"
                )

            deadline = time.monotonic() + self.max_wait_seconds
            task_url = f"{self.base_url}/tasks/{task_id}"
            while time.monotonic() < deadline:
                time.sleep(self.poll_interval_seconds)
                status_response = client.get(
                    task_url,
                    headers={"Authorization": f"Bearer {self.api_key}"},
                )
                status_response.raise_for_status()
                status_data = status_response.json()
                output = status_data.get("output") or {}
                status = str(output.get("task_status", "UNKNOWN")).upper()

                if status == "SUCCEEDED":
                    video_url = output.get("video_url")
                    if not video_url:
                        raise RuntimeError(
                            "Alibaba Cloud completed the task without a video URL."
                        )
                    return {
                        "video_url": video_url,
                        "task_id": task_id,
                        "actual_prompt": output.get("actual_prompt"),
                        "usage": status_data.get("usage") or {},
                    }

                if status in {"FAILED", "CANCELED", "UNKNOWN"}:
                    code = output.get("code") or status_data.get("code") or status
                    message = output.get("message") or status_data.get("message")
                    raise RuntimeError(
                        f"Alibaba Cloud video task {status}: {code} {message or ''}".strip()
                    )

        raise TimeoutError(
            f"Alibaba Cloud video task did not finish within {self.max_wait_seconds} seconds."
        )
