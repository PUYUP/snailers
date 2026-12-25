from celery import shared_task

from apps.live import videos


# In a queue of its own: drawing takes a while, and sign-in codes mustn't wait for it.
@shared_task(queue="videos")
def make_video(video_id: int, key: str) -> None:
    videos.make(video_id, key)
