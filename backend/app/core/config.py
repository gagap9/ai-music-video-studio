from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "AI Music Video Studio API"
    app_env: str = "development"
    api_v1_prefix: str = "/api/v1"
    database_url: str
    redis_url: str = "redis://localhost:6379/0"
    jwt_secret_key: str
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60

    storage_backend: str = "local"
    media_root: str = "/app/media"
    max_audio_upload_mb: int = 250
    max_image_upload_mb: int = 20
    max_generated_video_mb: int = 512
    max_video_scenes_per_generation: int = 120
    s3_endpoint_url: str | None = None
    s3_bucket: str | None = None
    s3_access_key_id: str | None = None
    s3_secret_access_key: str | None = None
    s3_region: str = "auto"
    s3_url_expiry_seconds: int = 900

    comfyui_url: str = "http://host.docker.internal:8188"
    comfyui_workflow_path: str = "/app/app/workflows/wan2_2_5b_i2v_api.json"
    comfyui_job_timeout_seconds: int = 7200
    comfyui_poll_interval_seconds: int = 3
    max_final_video_mb: int = 4096
    render_job_timeout_seconds: int = 21600

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")


settings = Settings()
