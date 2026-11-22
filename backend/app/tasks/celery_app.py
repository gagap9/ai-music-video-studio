from celery import Celery

from app.core.config import settings

celery_app = Celery(
    "ai_music_video_studio",
    broker=settings.redis_url,
    backend=settings.redis_url,
    include=[
        "app.tasks.music_analysis",
        "app.tasks.video_generation",
        "app.tasks.video_render",
    ],
)
celery_app.conf.update(
    task_serializer="json",
    accept_content=["json"],
    result_serializer="json",
    timezone="UTC",
    enable_utc=True,
    task_track_started=True,
    task_acks_late=True,
    task_reject_on_worker_lost=True,
    worker_prefetch_multiplier=1,
    task_time_limit=21600,
    task_soft_time_limit=21000,
)
