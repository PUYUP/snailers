from typing import Any

from django.db.models.signals import post_delete
from django.dispatch import receiver

from apps.core.media import forget_files
from apps.video.models import KeptVideo


@receiver(post_delete, sender=KeptVideo)
def video_removed(sender: Any, instance: KeptVideo, **kwargs: Any) -> None:
    """Thrown away, or gone with its maker."""
    if name := instance.file.name:
        forget_files([name])
