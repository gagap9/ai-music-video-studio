# Cloud Video Generation (Phase 4.5)

The video generator supports two cloud providers. **Alibaba Cloud Model Studio is the default low-cost provider**. fal.ai remains an optional premium provider. No local GPU or running laptop is required for video generation; the backend API, Celery worker, database, and media storage must be deployed on a cloud host.

## Default provider: Alibaba Cloud Wan 2.2 I2V Flash

- Model: \`wan2.2-i2v-flash\`
- Region: Singapore, deployment scope International.
- Input: one character reference image and a visual prompt.
- Output: silent five-second MP4 clips.
- Resolution: 480p or 720p.
- Reference price: US$0.015 per generated second at 480p and US$0.036 per generated second at 720p.
- The original MP3 remains in project storage and is added by the final video renderer.

### Free trial quota

Alibaba Cloud Model Studio lists a **50-second free quota** for \`wan2.2-i2v-flash\` in Singapore / International scope. The free quota for newly activated accounts is valid for 90 days, subject to account and model eligibility. Check the remaining quota and its expiry in the Model Studio console before a generation.

To avoid an unexpected pay-as-you-go charge, enable **Free Quota Only** for this model in the Singapore Model Studio console:

1. Open the Model Studio console for Singapore.
2. Go to Model Usage and open the Free Quota tab.
3. Find \`wan2.2-i2v-flash\`.
4. Enable the Free Quota Only switch.
5. Confirm that the switch is enabled before running a cloud job.

When Free Quota Only is enabled, requests stop with \`AllocationQuota.FreeTierOnly\` after the free quota is exhausted. The service does not charge for further calls. Without this protection, an account configured for pay-as-you-go can be charged after the quota runs out.

The API does not currently read the account's live remaining quota. The Flutter estimate therefore shows a range: the lower bound assumes all 50 free seconds remain; the upper bound assumes no free quota is available. The free allowance may already have been used or expired. A 3-minute video (180 generated seconds) is about US$1.95 at 480p or US$4.68 at 720p if the full 50-second free quota is still available; without free quota, the estimates are US$2.70 and US$6.48 respectively. These figures exclude retries, storage, hosting, taxes, and pricing changes.

Wan 2.2 I2V Flash always generates five seconds per request. If the final song segment is shorter, the renderer trims the last clip to the required timeline length. A full-song generation can exceed the trial quota; with Free Quota Only enabled, later scenes will stop when the allowance has been consumed. Use the trial quota to test image consistency and prompt quality first.

## Optional premium provider: fal.ai Wan 2.7 I2V

- Default model: \`fal-ai/wan/v2.7/image-to-video\`
- Input: character reference image, prompt, and the matching MP3 excerpt.
- Output resolution: 720p or 1080p; this application uses scene durations of 5, 10, or 15 seconds.
- Reference price used by the UI estimate: about US$0.10 per generated second at 720p and US$0.15 at 1080p. Confirm the current price in the fal.ai account before generating.

The fal.ai path sends the matching audio excerpt to the provider. The Alibaba path sends the image and prompt only; the original song stays in project storage and is added by the final renderer.

## Configuration

Configure these environment variables on **both the API and Celery worker** in the cloud deployment:

- \`VIDEO_DEFAULT_PROVIDER=alibaba\`
- \`ALIBABA_API_KEY\`: API key created in the Singapore region of Model Studio.
- \`ALIBABA_VIDEO_BASE_URL=https://dashscope-intl.aliyuncs.com/api/v1\`
- \`ALIBABA_VIDEO_MODEL=wan2.2-i2v-flash\`
- \`ALIBABA_POLL_INTERVAL_SECONDS=15\`
- \`ALIBABA_MAX_WAIT_SECONDS=1800\`

A workspace-specific Singapore endpoint can be configured instead:

\`\`\`text
https://<WorkspaceId>.ap-southeast-1.maas.aliyuncs.com/api/v1
\`\`\`

The legacy Singapore endpoint shown above is also supported by the provider documentation. The API key and endpoint must belong to the same region.

Optional fal.ai fallback:

- \`FAL_KEY\`
- \`FAL_VIDEO_MODEL=fal-ai/wan/v2.7/image-to-video\`

Keep provider keys on the backend and worker only. Never put them in Flutter, a mobile build, a public repository, or client-side environment variables. The API requires \`confirm_paid_generation=true\` before a generation or retry is queued.

## Privacy and storage

For Alibaba, the backend sends a Base64-encoded character reference image and scene prompt over HTTPS. It does not send the source MP3 to the video provider. For fal.ai, the backend sends the reference image and a trimmed MP3 excerpt. Do not submit sensitive images or audio unless you accept the provider's applicable terms and data handling.

Alibaba requires a reference image no larger than 10 MB. The worker sends the local media bytes directly as a data URI. The generated video URL is temporary, so the worker downloads it immediately and saves the MP4 into project media storage.

## Required project setup

1. Create a project and assign a band to it.
2. Upload an MP3 file as the project's \`music_track\`.
3. Upload at least one reference photo to a band character.
4. Run music analysis and wait until its status is completed.
5. Configure the selected provider key on both API and worker, with shared media storage.
6. For a trial-only account, enable Free Quota Only for \`wan2.2-i2v-flash\` in Model Studio before starting generation.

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

This phase creates and stores one clip per scene. It does not yet assemble clips into a complete music video, apply transitions, or mix the original MP3 into the final render; those are Phase 5 rendering tasks. Alibaba Wan 2.2 I2V Flash creates silent five-second clips. The final renderer must use the original soundtrack as the authoritative audio track. Image-to-video generation does not guarantee exact instrument technique, finger movement, lip-sync, or beat-level synchronization.

Development startup uses SQLAlchemy table creation. A production deployment must add and run database migrations before rollout.
