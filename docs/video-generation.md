# Cloud Video Generation (Phase 4.5)

The video generator supports two cloud providers. **Alibaba Cloud Model Studio is the default low-cost provider**. fal.ai remains available as an optional higher-cost provider. No local GPU or running laptop is required for either provider; the backend API and Celery worker must be deployed on a cloud host.

## Providers and pricing

### Default: Alibaba Cloud Wan 2.2 I2V Flash

- Model: \`wan2.2-i2v-flash\`
- Input: one character reference image plus a visual prompt.
- Output: silent 5-second MP4 clips.
- Resolution: 480p or 720p.
- Official reference prices for the Singapore / International deployment: US$0.015 per generated second at 480p and US$0.036 per generated second at 720p.
- The model generates a fixed five-second clip for every scene. The final renderer trims the last clip to fit the exact song duration and overlays the original MP3.
- Failed model calls are not billed according to the provider's billing documentation; successful output is billed by generated seconds.

Illustrative cost for a three-minute track with 36 five-second clips:
- 480p: about US$2.70.
- 720p: about US$6.48.

These are estimates before retries, taxes, storage, and any provider-side pricing changes. The actual rate and promotional/free credits must be checked in the selected Alibaba Cloud account and region. Do not assume an account receives free credits. The Singapore Model Studio region is the recommended starting point for Indonesia; the model, API key, and endpoint must belong to the same region.

### Optional: fal.ai Wan 2.7 I2V

- Model default: \`fal-ai/wan/v2.7/image-to-video\`
- Input: character reference image, prompt, and a short MP3 segment.
- Output resolution: 720p or 1080p; scene duration is 5, 10, or 15 seconds in this application.
- Reference pricing used by the UI estimate: about US$0.10 per generated second at 720p and US$0.15 at 1080p. Confirm the current price in the fal.ai account before generating.

The fal.ai path sends the matching audio excerpt to the provider. The Alibaba low-cost path sends the image and prompt only; the original song stays in project storage and is added by the final rendering pipeline.

## Configuration

Configure the following environment variables on **both the API and Celery worker** in your cloud deployment:

- \`VIDEO_DEFAULT_PROVIDER=alibaba\`
- \`ALIBABA_API_KEY\`: API key created in the Singapore region of Alibaba Cloud Model Studio.
- \`ALIBABA_VIDEO_BASE_URL=https://dashscope-intl.aliyuncs.com/api/v1\`
- \`ALIBABA_VIDEO_MODEL=wan2.2-i2v-flash\`
- \`ALIBABA_POLL_INTERVAL_SECONDS=15\`
- \`ALIBABA_MAX_WAIT_SECONDS=1800\`

A workspace-specific Singapore endpoint can be configured instead:

\`\`\`text
https://<WorkspaceId>.ap-southeast-1.maas.aliyuncs.com/api/v1
\`\`\`

The default legacy Singapore endpoint remains supported by the provider documentation. The endpoint and API key must be for the same region.

Optional fal.ai fallback:

- \`FAL_KEY\`
- \`FAL_VIDEO_MODEL=fal-ai/wan/v2.7/image-to-video\`

Keep provider keys on the backend and worker only. Never put them in Flutter, a mobile build, a public repository, or client-side environment variables. The API requires \`confirm_paid_generation=true\` before a generation or retry is queued.

## Privacy and storage

For Alibaba, the backend sends a base64-encoded character reference image and the scene prompt over HTTPS. It does not send the source MP3 to the video provider. For fal.ai, the backend sends the reference image and a trimmed MP3 excerpt. Do not submit sensitive images or audio unless you accept the provider's applicable terms and data handling.

Alibaba requires a reference image no larger than 10 MB. The application sends the local media bytes directly as a data URI; the provider's generated video URL is temporary, so the worker downloads it immediately and stores the MP4 in project media storage.

## Required project setup

1. Create a project and assign a band to it.
2. Upload an MP3 file as the project's \`music_track\`.
3. Upload at least one reference photo to a band character.
4. Run music analysis and wait until its status is completed.
5. Configure the selected provider key on both API and worker, with shared media storage.

The generator assigns available character reference photos to scenes in sequence. If only one character has a reference photo, it is reused for every scene.

## API

Create a generation:

\`\`\`http
POST /api/v1/projects/{project_id}/video-generations
Authorization: Bearer <access_token>
Content-Type: application/json
\`\`\`

Example request:

\`\`\`json
{
  "music_asset_id": "MEDIA_ASSET_ID",
  "provider": "alibaba",
  "scene_duration_seconds": 5,
  "resolution": "480p",
  "concept_prompt": "A cinematic live-band performance in a dramatic night-time venue",
  "confirm_paid_generation": true
}
\`\`\`

Supported values:
- \`provider\`: \`alibaba\` (default) or \`fal\`.
- Alibaba: fixed five-second clips, \`480p\` or \`720p\`.
- fal.ai: 5, 10, or 15-second clips, \`720p\` or \`1080p\`.

Read generation status and scene progress:
- \`GET /api/v1/video-generations/{generation_id}\`
- \`GET /api/v1/video-generations/{generation_id}/scenes\`
- \`GET /api/v1/projects/{project_id}/video-generations\`

Retry failed scenes only:

\`\`\`http
POST /api/v1/video-generations/{generation_id}/retry
Authorization: Bearer <access_token>
Content-Type: application/json

{"confirm_paid_generation": true}
\`\`\`

Retries skip completed scenes but can incur new provider charges.

Generated MP4 clips are stored as media assets with purpose \`generated_video\`. Use the existing asset download endpoint:

\`\`\`http
GET /api/v1/assets/{asset_id}/download
Authorization: Bearer <access_token>
\`\`\`

## Current limitations

This phase creates and stores one clip per scene. It does not yet assemble the clips into a complete music video, trim/transition every shot, or mix the original MP3 into the final render; those are Phase 5 rendering tasks. Alibaba Wan 2.2 I2V Flash creates silent five-second clips. The final renderer must use the original soundtrack as the authoritative audio track. Image-to-video generation does not guarantee exact instrument technique, finger movement, lip-sync, or beat-level synchronization.

Development startup uses SQLAlchemy table creation. A production deployment must add and run database migrations before rollout.
