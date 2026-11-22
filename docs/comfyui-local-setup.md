# Video Generation with Local ComfyUI

The application uses a locally hosted ComfyUI instance with the official Wan 2.2 TI2V 5B workflow. The local workflow runs on the user's own GPU and does not call fal.ai, Comfy API, partner nodes, or another paid video-generation endpoint.

## Hardware and storage

The target workflow is Wan 2.2 TI2V 5B. The official ComfyUI tutorial states that the 5B workflow should fit on 8 GB VRAM with ComfyUI native model offloading. This is a target, not a guarantee: generation may still fail or run slowly depending on system RAM, VAE decode memory, background GPU use, ComfyUI version, and other settings. Your RTX 4060 Laptop GPU has 8 GB VRAM, so this is the lighter local profile to try first. See the [ComfyUI Wan 2.2 tutorial](https://docs.comfy.org/tutorials/video/wan/wan2_2) and the [Wan 2.2 TI2V 5B model card](https://huggingface.co/Wan-AI/Wan2.2-TI2V-5B). The model card lists the model license as Apache 2.0. The model files are large:

- Diffusion model: wan2.2_ti2v_5B_fp16.safetensors (about 9.31 GB)
- Text encoder: umt5_xxl_fp8_e4m3fn_scaled.safetensors (about 6.27 GB)
- VAE: wan2.2_vae.safetensors (about 1.31 GB)

Plan for at least 18 GB free disk space for these files, plus temporary outputs and working space. The GPU can offload model data to system RAM, so available system RAM and SSD speed also affect whether generation succeeds and how long it takes. Generation on a laptop GPU will be much slower than on a high-end desktop GPU.

## Install ComfyUI on Windows

1. Install the official ComfyUI Windows portable build from https://www.comfy.org/download. Use the portable build for the Docker connection steps below so the server listen address can be configured explicitly.
2. Update ComfyUI to a current version that includes the Wan 2.2 5B workflow nodes.
3. From the application repository root, run the included PowerShell downloader. Replace the path with the ComfyUI code folder (the folder that contains main.py), preferably on a drive with at least 18 GB free:

   ~~~powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   .\scripts\setup_comfyui_wan22.ps1 -ComfyUIRoot "D:\ComfyUI_windows_portable\ComfyUI"
   ~~~

   The script downloads the official diffusion model, text encoder, and VAE into the correct model folders. If a download is interrupted, rerun the script to resume it.
4. For the Windows portable build, edit run_nvidia_gpu.bat in the portable folder so its existing ComfyUI main.py command also includes:

   ~~~text
   --listen 0.0.0.0 --port 8188
   ~~~

   Keep the existing embedded-Python and Windows portable arguments. The equivalent command is:

   ~~~powershell
   .\python_embeded\python.exe -s ComfyUI\main.py --windows-standalone-build --listen 0.0.0.0 --port 8188
   ~~~

5. Start ComfyUI and check that http://127.0.0.1:8188/system_stats returns JSON on the same computer.

Do not expose port 8188 directly to the public internet. The ComfyUI server endpoint does not provide application-level authentication by default. Keep access restricted to your own computer/private network and configure Windows Firewall accordingly.

## Connect the backend worker

The API and Celery worker must be able to reach the ComfyUI HTTP endpoint.

For Docker Desktop running on the same Windows PC, the default in .env.example is:

COMFYUI_URL=http://host.docker.internal:8188

Docker Desktop provides host.docker.internal for the API and worker containers. If ComfyUI runs on another machine, set COMFYUI_URL to that machine's private network URL. Do not use a public unauthenticated tunnel.

Important: a backend/worker running in GitHub Codespaces cannot reach ComfyUI running on your separate Windows laptop through host.docker.internal. That hostname points to the Codespaces machine, not the laptop. For a free local-GPU setup, run the API and worker on the same PC as ComfyUI, or use a properly secured private network connection. Codespaces can still be used to edit and review the source code.

## Workflow and generation behavior

The bundled API workflow is backend/app/workflows/wan2_2_5b_i2v_api.json. It generates image-to-video scenes at 24 FPS and 121 frames (about five seconds). The app supports 16:9 landscape (1280x704) and 9:16 portrait (704x1280) at the 720p-class Wan profile. Other ratios (such as 1:1 or 4:5) are rejected for video generation until a matching workflow profile is added.

The backend uploads each character reference image to the local ComfyUI /upload/image endpoint, submits the workflow to /prompt, polls /history/{prompt_id}, then downloads the saved video through /view. It stores the resulting MP4 as a project media asset.

The MP3 is analyzed by the existing backend pipeline to estimate song duration and BPM and to determine the scene schedule. Wan 2.2 TI2V 5B receives the character image and text prompt; this workflow does not use the MP3 as an audio-driven performance input. When all scenes complete, the local FFmpeg renderer trims and concatenates them on the song timeline and muxes the original MP3 as the authoritative soundtrack.

Exact instrument fingering, lip-sync, and beat-level performance synchronization are not guaranteed by this model.

## API

Check the locally configured ComfyUI service:

- GET /api/v1/video-provider/status

Create a generation:

~~~http
POST /api/v1/projects/{project_id}/video-generations
Authorization: Bearer <access_token>
Content-Type: application/json
~~~

~~~json
{
  "music_asset_id": "MEDIA_ASSET_ID",
  "scene_duration_seconds": 5,
  "resolution": "720p",
  "concept_prompt": "A cinematic Acehnese ethnic-rock performance on a dramatic concert stage"
}
~~~

Check the generation and scenes:

- GET /api/v1/video-generations/{generation_id}
- GET /api/v1/video-generations/{generation_id}/scenes
- GET /api/v1/projects/{project_id}/video-generations

Retry failed scenes:

- POST /api/v1/video-generations/{generation_id}/retry

## Cost

ComfyUI and the local Wan model are open-source/free to run on your own hardware. The application does not send video requests to a paid generation API. There is no per-clip provider bill, but there are still electricity, hardware-wear, storage, and time costs. Do not use Comfy Cloud or paid Comfy API deployments for this local-only configuration.


## Final render

After the scene generation job reaches COMPLETED, use the Flutter **Buat video final** action. The Celery worker uses FFmpeg to trim each clip to its timeline interval, assemble the full-length video, and add the original MP3 soundtrack. The output is saved in project media storage as a final MP4. Rendering runs on the API/worker host CPU; it does not use a paid rendering API.
