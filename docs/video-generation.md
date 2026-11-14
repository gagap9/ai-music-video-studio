# Video Generation (Phase 4)

Phase 4 adds the first provider-backed image-to-video pipeline. It creates short clips from band-character reference images, a prompt derived from the project concept and music analysis, and a short MP3 segment from the matching position in the original song.

## Provider and secrets

The initial provider adapter uses fal.ai with the Wan 2.7 image-to-video model.

Add these values to the backend .env file (or the equivalent secret manager in cloud deployment):

- FAL_KEY: fal.ai API key.
- FAL_VIDEO_MODEL: optional model override; default is fal-ai/wan/v2.7/image-to-video.
- MAX_VIDEO_SCENES_PER_GENERATION: maximum clip count for one generation; default is 120.
- MAX_GENERATED_VIDEO_MB: maximum downloaded clip size; default is 512 MB.

The key is read by the API and Celery worker. Never put it in Flutter, a mobile build, a public repository, or a client-side environment variable. Each generated scene is a paid provider request. The API therefore requires an explicit confirm_paid_generation=true field before it queues work.

## Data sent to the provider

For every scene, the backend uploads its character reference image and an MP3 segment cut from the original track at that scene's timeline position. The prompt and these two files are sent to fal.ai to generate the video clip. Do not use sensitive or private images/audio unless you are comfortable sharing them with the configured provider under its terms. The original full MP3 remains in project storage; the backend only uploads per-scene excerpts.

Wan 2.7 image-to-video supports a driving audio input. The provider accepts MP3/WAV excerpts of 2-30 seconds with a 15 MB limit. Output clip duration is 2-15 seconds, with 720p and 1080p resolutions. The application uses 5, 10, or 15 second clip settings and extracts the matching audio interval with FFmpeg before submitting it.

## Required project setup

1. Create a project and assign a band to it.
2. Upload an MP3 file as the project's music_track.
3. Upload at least one reference photo to a band character.
4. Run music analysis and wait until its status is completed.
5. Make sure the API and Celery worker are running with the same FAL_KEY and shared media storage.

The generator assigns available character reference photos to scenes in sequence. If only one character has a reference photo, it will be reused for every scene.

## API

Create a generation:

~~~http
POST /api/v1/projects/{project_id}/video-generations
Authorization: Bearer <access_token>
Content-Type: application/json
~~~

Example body:

~~~json
{
  "music_asset_id": "MEDIA_ASSET_ID",
  "scene_duration_seconds": 10,
  "resolution": "720p",
  "concept_prompt": "A cinematic live-band performance in a dramatic night-time venue",
  "confirm_paid_generation": true
}
~~~

Supported clip durations are 5, 10, and 15 seconds. Provider output supports 720p and 1080p. The default is 10-second clips at 720p. The API returns a generation ID and an initial status of queued.

Read the generation and progress:

- GET /api/v1/video-generations/{generation_id}
- GET /api/v1/video-generations/{generation_id}/scenes
- GET /api/v1/projects/{project_id}/video-generations

Retry only failed scenes:

~~~http
POST /api/v1/video-generations/{generation_id}/retry
Authorization: Bearer <access_token>
Content-Type: application/json

{"confirm_paid_generation": true}
~~~

Retry skips scenes that already completed and may create new provider charges for failed scenes.

Generated MP4 clips are stored as media assets with purpose generated_video. Use the existing asset download endpoint:

~~~http
GET /api/v1/assets/{asset_id}/download
Authorization: Bearer <access_token>
~~~

## What this phase does and does not do

This phase creates one AI-generated clip per scene and saves the results to project storage. It does not yet concatenate clips, trim every clip to exact timeline boundaries, or mix the original MP3 into a final full-length music video. Those are Phase 5 rendering/composition tasks. Passing a matching audio excerpt improves musical motion conditioning, but it does not guarantee exact instrument technique, finger movement, lip-sync, or beat-level synchronization. The final renderer will still use the original soundtrack as the authoritative audio track.

Development startup uses SQLAlchemy table creation. A production deployment must add and run database migrations before rollout.
