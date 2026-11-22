# AI Video Generation

The video-generation provider is self-hosted ComfyUI with the Wan 2.2 TI2V 5B model. It does not call fal.ai or another paid generation API.

For full model installation, Windows GPU configuration, Docker connectivity, and privacy notes, see [ComfyUI local setup](comfyui-local-setup.md).

## Requirements

- ComfyUI running on a machine with a supported GPU.
- Wan 2.2 TI2V 5B, its UMT5 text encoder, and Wan 2.2 VAE installed in ComfyUI model folders.
- The FastAPI API and Celery worker can reach the ComfyUI server at COMFYUI_URL.
- A project with a band assigned and at least one uploaded character reference image.
- A project MP3 with a completed music analysis.

## Current profile

- Model: Wan 2.2 TI2V 5B.
- Output: 720p-class 1280x704, 24 FPS.
- Clip duration: approximately 5 seconds (121 frames).
- Input to video model: character reference image and scene prompt.
- Original MP3: analyzed for duration/BPM and reserved as the final soundtrack; it is not sent as an audio-driven input to this TI2V workflow.

The app currently restricts this profile to five-second clips. Longer songs are split into sequential scenes. The final renderer assembles clips to the music timeline and muxes the original MP3.

## API

Check whether ComfyUI is reachable from the API/worker environment:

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

Read status:

- GET /api/v1/projects/{project_id}/video-generations
- GET /api/v1/video-generations/{generation_id}
- GET /api/v1/video-generations/{generation_id}/scenes

Retry a failed generation:

- POST /api/v1/video-generations/{generation_id}/retry

Generated MP4s are saved as project media assets and can be retrieved with:

- GET /api/v1/assets/{asset_id}/download

## Free usage and limitations

The local ComfyUI core and local model weights can be used without a paid per-request API. The user provides the GPU, electricity, disk space, and time. The Wan 2.2 model can be slow on an 8 GB laptop GPU because it uses model offloading.

The image-to-video workflow does not guarantee exact instrument fingering, lip-sync, or frame-accurate beat synchronization. It produces individual clips; the local FFmpeg renderer assembles them and adds the original MP3 as the final soundtrack.


## Final video rendering (local FFmpeg)

After all scenes in a generation show COMPLETED, create the final MP4:

~~~http
POST /api/v1/video-generations/{generation_id}/renders
Authorization: Bearer <access_token>
~~~

The render worker:
1. verifies that all scene files exist and their time ranges are contiguous;
2. trims each five-second Wan clip to its exact song-timeline interval;
3. scales/crops each clip to 1280x720 (16:9) or 720x1280 (9:16), then applies the project FPS;
4. concatenates clips in sequence and muxes the original project MP3 as the soundtrack;
5. encodes H.264/AAC MP4 and saves it as a project media asset with purpose final_video.

Read render jobs:

- GET /api/v1/video-generations/{generation_id}/renders
- GET /api/v1/video-renders/{render_id}

The Flutter project screen includes a **Buat video final** action after scene generation completes and a preview button after final rendering succeeds.

Rendering uses CPU/FFmpeg, not the Wan GPU. Keep the local API/worker and storage online until the render finishes. The output is limited by MAX_FINAL_VIDEO_MB (default 4096 MB) and RENDER_JOB_TIMEOUT_SECONDS (default 21600 seconds). Re-running the render endpoint creates a new render job/output; it does not incur a video-generation API charge.
