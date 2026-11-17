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

    # Cloud video generation. Alibaba is the low-cost default; fal.ai is optional.
    video_default_provider: str = "alibaba"
    alibaba_api_key: str | None = None
    alibaba_video_base_url: str = "https://dashscope-intl.aliyuncs.com/api/v1"
    alibaba_video_model: str = "wan2.2-i2v-flash"
    alibaba_poll_interval_seconds: int = 15
    alibaba_max_wait_seconds: int = 1800
    fal_key: str | None = None
    fal_video_model: str = "fal-ai/wan/v2.7/image-to-video"

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")


settings = Settings()
