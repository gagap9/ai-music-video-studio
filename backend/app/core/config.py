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
    video_default_provider: str = "comfyui"
    alibaba_api_key: str | None = None
    alibaba_video_base_url: str = "https://dashscope-intl.aliyuncs.com/api/v1"
    alibaba_video_model: str = "wan2.2-i2v-flash"
    alibaba_poll_interval_seconds: int = 15
    alibaba_max_wait_seconds: int = 1800
    fal_key: str | None = None
    fal_video_model: str = "fal-ai/wan/v2.7/image-to-video"

    # RunPod ComfyUI cloud. A RunPod Pod is created on first use, reused from
    # Redis, and stopped after each job. A network volume can preserve models
    # if the Pod itself must later be replaced.
    runpod_api_key: str | None = None
    runpod_ssh_public_key: str | None = None
    runpod_ssh_private_key: str | None = None
    runpod_comfyui_pod_id: str | None = None
    runpod_comfyui_template_id: str = "cw3nka7d08"
    runpod_comfyui_gpu_type: str = "NVIDIA GeForce RTX 4090"
    runpod_comfyui_min_vram_gb: int = 24
    runpod_comfyui_cloud: str = "COMMUNITY"
    runpod_comfyui_pod_name: str = "ai-music-video-studio-comfyui"
    runpod_comfyui_network_volume_id: str | None = None
    runpod_comfyui_volume_mount_path: str = "/workspace"
    runpod_comfyui_stop_after_job: bool = True
    runpod_comfyui_start_timeout_seconds: int = 900
    runpod_comfyui_job_timeout_seconds: int = 3600
    runpod_comfyui_model_setup_timeout_seconds: int = 3600
    runpod_comfyui_poll_interval_seconds: int = 5
    runpod_comfyui_lock_timeout_seconds: int = 21600
    runpod_comfyui_lock_wait_seconds: int = 60
    runpod_comfyui_fps: int = 24
    runpod_comfyui_model: str = "wan2.2-ti2v-5b"
    runpod_comfyui_workflow_path: str = "/app/workflows/wan22_ti2v_5b_api.json"
    runpod_comfyui_image_node_id: str | None = None
    runpod_comfyui_positive_prompt_node_id: str | None = "6"
    runpod_comfyui_negative_prompt_node_id: str | None = "7"
    runpod_comfyui_video_node_id: str | None = "55"
    runpod_comfyui_sampler_node_id: str | None = "3"
    runpod_comfyui_create_video_node_id: str | None = "57"
    runpod_comfyui_cost_per_hour: float = 0.89
    runpod_comfyui_estimated_seconds_per_5s_clip: int = 240
    runpod_comfyui_cold_start_billable_seconds: int = 600

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")


settings = Settings()
