"""RunPod-managed ComfyUI runtime and workflow execution.

The application starts one persistent RunPod Pod when needed, sends image-to-video
workflows through ComfyUI's HTTP API, downloads the result into local worker
storage, then stops the Pod to release GPU compute. Pod storage is retained.
"""
from __future__ import annotations

import copy
import json
import logging
import mimetypes
import os
import socket
import subprocess
import tempfile
import time
import uuid
from pathlib import Path
from typing import Any
from urllib.parse import quote

import httpx
from redis import Redis
from redis.exceptions import LockError

from app.core.config import settings

logger = logging.getLogger(__name__)

RUNPOD_V2_BASE_URL = "https://rest.runpod.io/v2"
COMFYUI_PORT = 8188
POD_CACHE_KEY = "ai-music-video-studio:runpod-comfyui:pod-id"
POD_LOCK_KEY = "ai-music-video-studio:runpod-comfyui:gpu-lock"
VIDEO_EXTENSIONS = {".mp4", ".webm", ".mov"}


def _replace_placeholders(value: Any, replacements: dict[str, str]) -> Any:
    if isinstance(value, dict):
        return {
            key: _replace_placeholders(item, replacements)
            for key, item in value.items()
        }
    if isinstance(value, list):
        return [_replace_placeholders(item, replacements) for item in value]
    if isinstance(value, str):
        for placeholder, replacement in replacements.items():
            value = value.replace(placeholder, replacement)
        return value
    return value


def build_comfyui_api_workflow(
    template: dict[str, Any],
    *,
    image_filename: str,
    prompt: str,
    negative_prompt: str,
    width: int,
    height: int,
    frames: int,
    fps: int,
    seed: int,
    image_node_id: str | None = None,
    positive_prompt_node_id: str | None = None,
    negative_prompt_node_id: str | None = None,
    video_node_id: str | None = None,
    sampler_node_id: str | None = None,
    create_video_node_id: str | None = None,
) -> dict[str, Any]:
    """Inject scene values into a ComfyUI API-format workflow.

    Export the workflow from ComfyUI using Save (API Format). Use the
    {{IMAGE_FILENAME}}, {{PROMPT}}, {{NEGATIVE_PROMPT}}, {{WIDTH}},
    {{HEIGHT}}, {{FRAMES}}, {{FPS}}, and {{SEED}} placeholders where useful.
    Explicit node IDs provide a fallback for image/prompt/video input fields.
    """
    if not isinstance(template, dict) or not template:
        raise ValueError("ComfyUI workflow must be a non-empty API-format object.")

    image_placeholder_used = "{{IMAGE_FILENAME}}" in json.dumps(template)
    positive_placeholder_used = "{{PROMPT}}" in json.dumps(template)
    replacements = {
        "{{IMAGE_FILENAME}}": image_filename,
        "{{PROMPT}}": prompt,
        "{{NEGATIVE_PROMPT}}": negative_prompt,
        "{{WIDTH}}": str(width),
        "{{HEIGHT}}": str(height),
        "{{FRAMES}}": str(frames),
        "{{FPS}}": str(fps),
        "{{SEED}}": str(seed),
        "{{DURATION_SECONDS}}": str(frames / max(fps, 1)),
    }
    workflow = _replace_placeholders(copy.deepcopy(template), replacements)

    def set_input(node_id: str, field: str, value: Any) -> None:
        node = workflow.get(str(node_id))
        if not isinstance(node, dict) or not isinstance(node.get("inputs"), dict):
            raise ValueError(f"Configured ComfyUI node {node_id} was not found.")
        node["inputs"][field] = value

    image_was_set = image_placeholder_used
    if image_node_id:
        set_input(image_node_id, "image", image_filename)
        image_was_set = True
    else:
        image_nodes = [
            node
            for node in workflow.values()
            if isinstance(node, dict)
            and "LoadImage" in str(node.get("class_type", ""))
            and isinstance(node.get("inputs"), dict)
            and "image" in node["inputs"]
        ]
        if image_nodes:
            image_nodes[0]["inputs"]["image"] = image_filename
            image_was_set = True

    if not image_was_set:
        raise ValueError(
            "ComfyUI workflow must use {{IMAGE_FILENAME}} or configure an image LoadImage node ID."
        )

    if positive_prompt_node_id:
        set_input(positive_prompt_node_id, "text", prompt)
        positive_placeholder_used = True
    if negative_prompt_node_id:
        set_input(negative_prompt_node_id, "text", negative_prompt)
    if not positive_placeholder_used:
        raise ValueError(
            "ComfyUI workflow must use {{PROMPT}} or configure a positive prompt node ID."
        )
    if video_node_id:
        node = workflow.get(str(video_node_id))
        if not isinstance(node, dict) or not isinstance(node.get("inputs"), dict):
            raise ValueError(f"Configured ComfyUI video node {video_node_id} was not found.")
        node["inputs"].update(
            {"width": width, "height": height, "length": frames}
        )
    if sampler_node_id:
        set_input(sampler_node_id, "seed", seed)
    if create_video_node_id:
        set_input(create_video_node_id, "fps", fps)

    unresolved: list[str] = []

    def find_unresolved(value: Any) -> None:
        if isinstance(value, dict):
            for item in value.values():
                find_unresolved(item)
        elif isinstance(value, list):
            for item in value:
                find_unresolved(item)
        elif isinstance(value, str) and "{{" in value and "}}" in value:
            unresolved.append(value)

    find_unresolved(workflow)
    if unresolved:
        raise ValueError(
            "ComfyUI workflow contains unresolved placeholders: "
            + ", ".join(sorted(set(unresolved))[:8])
        )

    for node_id, node in workflow.items():
        if not isinstance(node, dict) or "class_type" not in node or "inputs" not in node:
            raise ValueError(
                f"Workflow node {node_id} is not in ComfyUI API format. "
                "Export it with Save (API Format)."
            )
    return workflow


def _find_video_output(history_entry: dict[str, Any]) -> dict[str, str]:
    outputs = history_entry.get("outputs")
    if not isinstance(outputs, dict):
        raise RuntimeError("ComfyUI completed the workflow without any output nodes.")

    candidates: list[dict[str, Any]] = []
    for node_output in outputs.values():
        if not isinstance(node_output, dict):
            continue
        for value in node_output.values():
            if isinstance(value, list):
                candidates.extend(
                    item for item in value if isinstance(item, dict)
                )

    for item in candidates:
        filename = item.get("filename")
        if not isinstance(filename, str):
            continue
        if Path(filename).suffix.lower() in VIDEO_EXTENSIONS:
            return {
                "filename": filename,
                "subfolder": str(item.get("subfolder") or ""),
                "type": str(item.get("type") or "output"),
            }
    raise RuntimeError(
        "No MP4, WEBM, or MOV file was found in ComfyUI workflow outputs. "
        "The workflow must end with a video-save node."
    )


class RunPodComfyUI:
    """Lifecycle manager for one persistent ComfyUI Pod on RunPod."""

    def __init__(self) -> None:
        if not settings.runpod_api_key:
            raise RuntimeError("RUNPOD_API_KEY is not configured on the worker.")
        if not settings.runpod_ssh_public_key or not settings.runpod_ssh_private_key:
            raise RuntimeError(
                "RUNPOD_SSH_PUBLIC_KEY and RUNPOD_SSH_PRIVATE_KEY are required "
                "to keep the ComfyUI HTTP port private."
            )
        self.redis = Redis.from_url(settings.redis_url, decode_responses=True)
        self.api = httpx.Client(
            base_url=RUNPOD_V2_BASE_URL,
            headers={"Authorization": f"Bearer {settings.runpod_api_key}"},
            timeout=httpx.Timeout(90.0, connect=20.0),
        )
        self.comfy: httpx.Client | None = None
        self.lock = None
        self.pod_id: str | None = None
        self.base_url: str | None = None
        self.ssh_process: subprocess.Popen | None = None
        self.ssh_key_path: str | None = None
        self.started = False
        self.closed = False
        self.dynamic_pod = not bool(settings.runpod_comfyui_pod_id)

    def _api_request(
        self, method: str, path: str, *, json_body: dict[str, Any] | None = None
    ) -> dict[str, Any]:
        response = self.api.request(method, path, json=json_body)
        if response.is_error:
            detail = response.text[:1000]
            raise RuntimeError(
                f"RunPod API request failed ({response.status_code}): {detail}"
            )
        if response.status_code == 204 or not response.content:
            return {}
        payload = response.json()
        return payload if isinstance(payload, dict) else {}

    def _create_pod(self) -> str:
        gpu = {
            "id": settings.runpod_comfyui_gpu_type,
            "count": 1,
            "minRamPerGpu": settings.runpod_comfyui_min_vram_gb,
        }
        body: dict[str, Any] = {
            "name": settings.runpod_comfyui_pod_name,
            "templateId": settings.runpod_comfyui_template_id,
            "cloud": settings.runpod_comfyui_cloud.upper(),
            "gpu": gpu,
            # Do not expose ComfyUI's unauthenticated HTTP port. The worker
            # reaches localhost:8188 through a private-key-authenticated SSH tunnel.
            "ports": ["22/tcp"],
            "supportPublicIp": True,
            "startSsh": True,
            "env": [
                {
                    "key": "PUBLIC_KEY",
                    "value": settings.runpod_ssh_public_key.strip(),
                }
            ],
        }
        if settings.runpod_comfyui_network_volume_id:
            body["mounts"] = {
                "network": [
                    {
                        "volumeId": settings.runpod_comfyui_network_volume_id,
                        "path": settings.runpod_comfyui_volume_mount_path,
                    }
                ]
            }
        pod = self._api_request("POST", "/pods", json_body=body)
        pod_id = pod.get("id")
        if not isinstance(pod_id, str) or not pod_id:
            raise RuntimeError("RunPod created a Pod but did not return its ID.")
        self.redis.set(POD_CACHE_KEY, pod_id)
        logger.info("Created RunPod ComfyUI Pod %s", pod_id)
        return pod_id

    def _resolve_pod_id(self) -> str:
        configured = settings.runpod_comfyui_pod_id
        if configured:
            return configured
        cached = self.redis.get(POD_CACHE_KEY)
        if cached:
            return str(cached)
        return self._create_pod()

    def _pod(self) -> dict[str, Any]:
        if not self.pod_id:
            raise RuntimeError("RunPod Pod ID has not been resolved.")
        return self._api_request("GET", f"/pods/{quote(self.pod_id, safe='')}")

    def _start_pod_if_needed(self) -> None:
        pod = self._pod()
        status = str(pod.get("desiredStatus") or "").upper()
        if status == "TERMINATED":
            if self.dynamic_pod:
                self.redis.delete(POD_CACHE_KEY)
                self.pod_id = self._create_pod()
            else:
                raise RuntimeError(
                    "Configured RunPod ComfyUI Pod is terminated. Create or configure a new Pod."
                )
        elif status != "RUNNING":
            self._api_request(
                "POST",
                f"/pods/{quote(self.pod_id or '', safe='')}/action",
                json_body={"action": "start"},
            )
        self.started = True

    @staticmethod
    def _ssh_endpoint(pod: dict[str, Any]) -> tuple[str, int, str] | None:
        ssh = pod.get("ssh") or {}
        direct = ssh.get("direct") or {}
        if direct.get("host") and direct.get("port"):
            return (
                str(direct["host"]),
                int(direct["port"]),
                str(direct.get("username") or "root"),
            )

        runtime = pod.get("runtime") or {}
        for mapping in runtime.get("ports") or []:
            if not isinstance(mapping, dict):
                continue
            private_port = mapping.get("privatePort") or mapping.get("port")
            public_port = mapping.get("publicPort")
            host = mapping.get("ip") or pod.get("publicIp")
            if str(private_port) == "22" and host and public_port:
                return str(host), int(public_port), "root"

        port_mappings = pod.get("portMappings") or {}
        ssh_port = port_mappings.get("22")
        if isinstance(ssh_port, dict):
            host = ssh_port.get("ip") or pod.get("publicIp")
            port = ssh_port.get("publicPort") or ssh_port.get("port")
            if host and port:
                return str(host), int(port), "root"
        if isinstance(ssh_port, list) and ssh_port:
            ssh_port = ssh_port[0]
        if isinstance(ssh_port, int) and pod.get("publicIp"):
            return str(pod["publicIp"]), ssh_port, "root"
        return None

    @staticmethod
    def _free_local_port() -> int:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            sock.bind(("127.0.0.1", 0))
            return int(sock.getsockname()[1])

    def _open_ssh_tunnel(self, host: str, port: int, username: str) -> int:
        private_key = (settings.runpod_ssh_private_key or "").replace("\\n", "\n").strip()
        if not private_key:
            raise RuntimeError("RUNPOD_SSH_PRIVATE_KEY is empty.")
        key_file = tempfile.NamedTemporaryFile(
            prefix="runpod-comfyui-ssh-",
            suffix=".key",
            delete=False,
            mode="w",
            encoding="utf-8",
        )
        self.ssh_key_path = key_file.name
        try:
            os.chmod(self.ssh_key_path, 0o600)
            key_file.write(private_key + "\n")
            key_file.close()
            local_port = self._free_local_port()
            command = [
                "ssh",
                "-N",
                "-L",
                f"127.0.0.1:{local_port}:127.0.0.1:{COMFYUI_PORT}",
                "-i",
                self.ssh_key_path,
                "-p",
                str(port),
                "-o",
                "BatchMode=yes",
                "-o",
                "IdentitiesOnly=yes",
                "-o",
                "PreferredAuthentications=publickey",
                "-o",
                "PasswordAuthentication=no",
                "-o",
                "StrictHostKeyChecking=no",
                "-o",
                "UserKnownHostsFile=/dev/null",
                "-o",
                "ExitOnForwardFailure=yes",
                "-o",
                "ConnectTimeout=20",
                "-o",
                "ServerAliveInterval=30",
                f"{username}@{host}",
            ]
            self.ssh_process = subprocess.Popen(
                command,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            self.base_url = f"http://127.0.0.1:{local_port}"
            self.comfy = httpx.Client(
                base_url=self.base_url,
                timeout=httpx.Timeout(300.0, connect=10.0),
                follow_redirects=False,
            )
            return local_port
        except Exception:
            key_file.close()
            raise

    def _wait_for_comfyui(self) -> None:
        if not self.pod_id:
            raise RuntimeError("RunPod Pod ID is unavailable.")
        deadline = time.monotonic() + settings.runpod_comfyui_start_timeout_seconds
        ssh_ready_deadline = min(deadline, time.monotonic() + 180)
        endpoint: tuple[str, int, str] | None = None
        last_error = "Waiting for the authenticated RunPod SSH endpoint."

        while time.monotonic() < ssh_ready_deadline:
            pod = self._pod()
            endpoint = self._ssh_endpoint(pod)
            if endpoint:
                break
            time.sleep(settings.runpod_comfyui_poll_interval_seconds)

        if endpoint is None:
            raise TimeoutError(
                "RunPod did not publish the SSH endpoint. Check that the Pod "
                "was created with 22/tcp and PUBLIC_KEY."
            )

        local_port = self._open_ssh_tunnel(*endpoint)
        last_error = "ComfyUI is still starting behind the SSH tunnel."
        while time.monotonic() < deadline:
            if self.ssh_process and self.ssh_process.poll() is not None:
                raise RuntimeError(
                    "RunPod SSH tunnel exited unexpectedly. Verify the SSH key "
                    "pair and Pod public TCP port."
                )
            try:
                response = self.comfy.get("/system_stats", timeout=15.0)
                if response.status_code == 200:
                    logger.info(
                        "Connected to private ComfyUI port through SSH tunnel on localhost:%s",
                        local_port,
                    )
                    self._ensure_wan_models(*endpoint)
                    return
                last_error = f"ComfyUI health check returned HTTP {response.status_code}."
            except httpx.HTTPError as exc:
                last_error = str(exc)
            time.sleep(settings.runpod_comfyui_poll_interval_seconds)
        raise TimeoutError(
            "ComfyUI did not become ready before the start timeout. " + last_error
        )

    def _ensure_wan_models(self, host: str, port: int, username: str) -> None:
        script_path = (
            Path(__file__).resolve().parents[2]
            / "scripts"
            / "setup_wan22_ti2v_5b.sh"
        )
        if not script_path.is_file():
            raise RuntimeError(
                "Wan 2.2 model bootstrap script is missing from the backend image."
            )
        if not self.ssh_key_path:
            raise RuntimeError("RunPod SSH private key was not prepared.")

        command = [
            "ssh",
            "-i",
            self.ssh_key_path,
            "-p",
            str(port),
            "-o",
            "BatchMode=yes",
            "-o",
            "IdentitiesOnly=yes",
            "-o",
            "PreferredAuthentications=publickey",
            "-o",
            "PasswordAuthentication=no",
            "-o",
            "StrictHostKeyChecking=no",
            "-o",
            "UserKnownHostsFile=/dev/null",
            "-o",
            "ConnectTimeout=20",
            "-o",
            "ServerAliveInterval=30",
            f"{username}@{host}",
            "bash -s",
        ]
        try:
            result = subprocess.run(
                command,
                input=script_path.read_text(encoding="utf-8"),
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                timeout=settings.runpod_comfyui_model_setup_timeout_seconds,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise TimeoutError(
                "Wan model download exceeded RUNPOD_COMFYUI_MODEL_SETUP_TIMEOUT_SECONDS."
            ) from exc
        if result.returncode != 0:
            output = (result.stdout or "")[-3000:]
            raise RuntimeError(
                "Could not prepare Wan 2.2 TI2V 5B model files on the RunPod volume. "
                + output
            )

        expected_models = {
            "diffusion_models": "wan2.2_ti2v_5B_fp16.safetensors",
            "vae": "wan2.2_vae.safetensors",
            "text_encoders": "umt5_xxl_fp8_e4m3fn_scaled.safetensors",
        }
        for folder, filename in expected_models.items():
            response = self.comfy.get(f"/models/{folder}", timeout=30.0)
            response.raise_for_status()
            available = response.json()
            if not isinstance(available, list) or filename not in available:
                raise RuntimeError(
                    f"ComfyUI does not list required model {folder}/{filename}. "
                    "Check the RunPod template's /workspace persistent volume."
                )
        logger.info("Wan 2.2 TI2V 5B models are present on the persistent RunPod volume.")

    def start(self) -> None:
        self.lock = self.redis.lock(
            POD_LOCK_KEY,
            timeout=settings.runpod_comfyui_lock_timeout_seconds,
            blocking_timeout=settings.runpod_comfyui_lock_wait_seconds,
        )
        try:
            if not self.lock.acquire(blocking=True):
                raise RuntimeError(
                    "Another ComfyUI cloud generation is using the GPU. Retry shortly."
                )
            self.pod_id = self._resolve_pod_id()
            self._start_pod_if_needed()
            self._wait_for_comfyui()
        except Exception:
            self.stop()
            raise

    def generate(
        self,
        *,
        image_path: str,
        prompt: str,
        negative_prompt: str,
        duration_seconds: int,
        resolution: str,
        sequence: int,
    ) -> tuple[str, dict[str, Any]]:
        if not self.comfy:
            raise RuntimeError("ComfyUI runtime has not been started.")
        template_path = Path(settings.runpod_comfyui_workflow_path or "")
        if not template_path.is_file():
            raise RuntimeError(
                "COMFYUI_WORKFLOW_PATH must point to an API-format Wan image-to-video workflow."
            )

        image = Path(image_path)
        if not image.is_file():
            raise RuntimeError("Character reference image is missing.")
        if image.stat().st_size > settings.max_image_upload_mb * 1024 * 1024:
            raise RuntimeError("Character reference image exceeds the upload limit.")
        mime_type = mimetypes.guess_type(image.name)[0] or "application/octet-stream"

        with image.open("rb") as source:
            upload = self.comfy.post(
                "/upload/image",
                data={"type": "input", "overwrite": "true"},
                files={"image": (image.name, source, mime_type)},
                timeout=120.0,
            )
        upload.raise_for_status()
        upload_result = upload.json()
        uploaded_name = upload_result.get("name")
        if not isinstance(uploaded_name, str) or not uploaded_name:
            raise RuntimeError("ComfyUI did not return the uploaded image filename.")

        try:
            template = json.loads(template_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise RuntimeError("ComfyUI workflow JSON could not be read.") from exc

        fps = settings.runpod_comfyui_fps
        frames = max(5, int(duration_seconds * fps) + 1)
        width, height = _resolution_dimensions(resolution)
        workflow = build_comfyui_api_workflow(
            template,
            image_filename=uploaded_name,
            prompt=prompt,
            negative_prompt=negative_prompt,
            width=width,
            height=height,
            frames=frames,
            fps=fps,
            seed=uuid.uuid4().int % (2**31 - 1),
            image_node_id=settings.runpod_comfyui_image_node_id,
            positive_prompt_node_id=settings.runpod_comfyui_positive_prompt_node_id,
            negative_prompt_node_id=settings.runpod_comfyui_negative_prompt_node_id,
            video_node_id=settings.runpod_comfyui_video_node_id,
            sampler_node_id=settings.runpod_comfyui_sampler_node_id,
            create_video_node_id=settings.runpod_comfyui_create_video_node_id,
        )

        submitted = self.comfy.post(
            "/prompt",
            json={"prompt": workflow},
            timeout=60.0,
        )
        submitted.raise_for_status()
        submission = submitted.json()
        prompt_id = submission.get("prompt_id")
        if not isinstance(prompt_id, str) or not prompt_id:
            details = submission.get("error") or submission.get("node_errors")
            raise RuntimeError(f"ComfyUI rejected the workflow: {details}")

        deadline = time.monotonic() + settings.runpod_comfyui_job_timeout_seconds
        history_entry: dict[str, Any] | None = None
        while time.monotonic() < deadline:
            history_response = self.comfy.get(
                f"/history/{quote(prompt_id, safe='')}",
                timeout=30.0,
            )
            history_response.raise_for_status()
            history = history_response.json()
            candidate = history.get(prompt_id) if isinstance(history, dict) else None
            if isinstance(candidate, dict):
                status = candidate.get("status") or {}
                if isinstance(status, dict) and status.get("status_str") == "error":
                    raise RuntimeError(
                        f"ComfyUI workflow failed: {status.get('messages') or 'unknown node error'}"
                    )
                if isinstance(status, dict) and status.get("completed") is True:
                    history_entry = candidate
                    break
                if isinstance(candidate.get("outputs"), dict) and candidate["outputs"]:
                    history_entry = candidate
                    break
            time.sleep(settings.runpod_comfyui_poll_interval_seconds)

        if history_entry is None:
            raise TimeoutError(
                f"ComfyUI workflow {prompt_id} exceeded the configured job timeout."
            )

        output_file = _find_video_output(history_entry)
        output_fd, output_path = tempfile.mkstemp(
            prefix=f"comfyui-scene-{sequence:03d}-",
            suffix=Path(output_file["filename"]).suffix.lower(),
        )
        total = 0
        limit = settings.max_generated_video_mb * 1024 * 1024
        try:
            with os.fdopen(output_fd, "wb") as target:
                with self.comfy.stream(
                    "GET",
                    "/view",
                    params=output_file,
                    timeout=300.0,
                ) as downloaded:
                    downloaded.raise_for_status()
                    for chunk in downloaded.iter_bytes():
                        total += len(chunk)
                        if total > limit:
                            raise RuntimeError(
                                "ComfyUI output exceeds the configured generated-video size limit."
                            )
                        target.write(chunk)
            if total == 0:
                raise RuntimeError("ComfyUI returned an empty video file.")
        except Exception:
            Path(output_path).unlink(missing_ok=True)
            raise

        return output_path, {
            "provider": "comfyui",
            "prompt_id": prompt_id,
            "source_filename": output_file["filename"],
            "actual_prompt": prompt,
            "usage": {"frames": frames, "fps": fps, "width": width, "height": height},
        }

    def stop(self) -> None:
        if self.closed:
            return
        try:
            if (
                self.started
                and self.pod_id
                and settings.runpod_comfyui_stop_after_job
                and not self.api.is_closed
            ):
                self._api_request(
                    "POST",
                    f"/pods/{quote(self.pod_id, safe='')}/action",
                    json_body={"action": "stop"},
                )
                logger.info("Stopped RunPod ComfyUI Pod %s", self.pod_id)
        except Exception:
            logger.exception("Could not stop RunPod ComfyUI Pod %s", self.pod_id)
        finally:
            self.started = False
            if self.comfy:
                self.comfy.close()
                self.comfy = None
            if self.ssh_process and self.ssh_process.poll() is None:
                self.ssh_process.terminate()
                try:
                    self.ssh_process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    self.ssh_process.kill()
                    self.ssh_process.wait(timeout=5)
            self.ssh_process = None
            if self.ssh_key_path:
                Path(self.ssh_key_path).unlink(missing_ok=True)
                self.ssh_key_path = None
            if not self.api.is_closed:
                self.api.close()
            if self.lock:
                try:
                    self.lock.release()
                except LockError:
                    logger.warning("RunPod ComfyUI GPU lock had already expired.")
                finally:
                    self.lock = None
            self.redis.close()
            self.closed = True


def _resolution_dimensions(resolution: str) -> tuple[int, int]:
    resolutions = {
        "480p": (832, 480),
        "720p": (1280, 704),
    }
    try:
        return resolutions[resolution]
    except KeyError as exc:
        raise ValueError("ComfyUI RunPod output supports 480p or 720p.") from exc
