# Video Generation with Local ComfyUI

The application uses a locally hosted ComfyUI instance with the official Wan 2.2 TI2V 5B workflow. The local workflow runs on the user's own GPU and does not call fal.ai, Comfy API, partner nodes, or another paid video-generation endpoint.

## Hardware and storage

The target workflow is Wan 2.2 TI2V 5B. ComfyUI documents this workflow as suitable for 8 GB VRAM with native model offloading. The model files are large:

- Diffusion model: wan2.2_ti2v_5B_fp16.safetensors (about 9.31 GB)
- Text encoder: umt5_xxl_fp8_e4m3fn_scaled.safetensors (about 6.27 GB)
- VAE: wan2.2_vae.safetensors (about 1.31 GB)

Plan for at least 18 GB free disk space for these files, plus temporary outputs and working space. The GPU can offload model data to system RAM, so available system RAM and SSD speed also affect whether generation succeeds and how long it takes. Generation on a laptop GPU will be much slower than on a high-end desktop GPU.

## Install ComfyUI on Windows

1. Install the official ComfyUI desktop or portable build from https://www.comfy.org/download.
2. Update ComfyUI to a current version that includes the Wan 2.2 5B workflow nodes.
3. Download the three model files from the official Comfy-Org repositories:
   - Diffusion model: https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/diffusion_models/wan2.2_ti2v_5B_fp16.safetensors
   - Text encoder: https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors
   - VAE: https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/vae/wan2.2_vae.safetensors
4. Put the files in these directories:
   - ComfyUI/models/diffusion_models/
   - ComfyUI/models/text_encoders/
   - ComfyUI/models/vae/
5. Start ComfyUI with its HTTP server listening on port 8188. When the API and worker run in Docker on the same Windows PC, use:
   python main.py --listen 0.0.0.0 --port 8188
6. Check that http://127.0.0.1:8188/system_stats returns JSON on the same computer.

Do not expose port 8188 directly to the public internet. The ComfyUI server endpoint does not provide application-level authentication by default. Keep access restricted to your own computer/private network and configure Windows Firewall accordingly.

## Connect the backend worker

The API and Celery worker must be able to reach the ComfyUI HTTP endpoint.

For Docker Desktop running on the same Windows PC, the default in .env.example is:

COMFYUI_URL=http://host.docker.internal:8188

The compose file maps host.docker.internal to the Docker host for the API and worker containers. If ComfyUI runs on another machine, set COMFYUI_URL to that machine's private network URL. Do not use a public unauthenticated tunnel.

Important: a backend/worker running in GitHub Codespaces cannot reach ComfyUI running on your separate Windows laptop through host.docker.internal. That hostname points to the Codespaces machine, not the laptop. For a free local-GPU setup, run the API and worker on the same PC as ComfyUI, or use a properly secured private network connection. Codespaces can still be used to edit and review the source code.

## Workflow and generation behavior

The bundled API workflow is backend/app/workflows/wan2_2_5b_i2v_api.json. It generates image-to-video scenes at 1280x704, 24 FPS, 121 frames (about five seconds). The app currently restricts this model profile to 5-second clips at 720p.

The backend uploads each character reference image to the local ComfyUI /upload/image endpoint, submits the workflow to /prompt, polls /history/{prompt_id}, then downloads the saved video through /view. It stores the resulting MP4 as a project media asset.

The MP3 is analyzed by the existing backend pipeline to estimate song duration and BPM and to determine the scene schedule. Wan 2.2 TI2V 5B receives the character image and text prompt; this workflow does not use the MP3 as an audio-driven performance input. The original MP3 remains the authoritative soundtrack for the later final-rendering phase. Music-aware scene cutting, beat-aligned editing, final audio muxing, and export are Phase 5 work.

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
