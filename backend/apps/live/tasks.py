from celery import shared_task

from apps.live import plans, videos


@shared_task
def make_video(video_id: int, key: str) -> None:
    videos.make(video_id, key)


@shared_task
def tell_makers() -> None:
    plans.tell_makers()
