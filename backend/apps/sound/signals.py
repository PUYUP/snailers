from typing import Any

from django.db.models.signals import post_delete
from django.dispatch import receiver

from apps.core.media import forget_files
from apps.sound.models import Share


@receiver(post_delete, sender=Share)
def share_removed(sender: type[Share], instance: Share, **kwargs: Any) -> None:
    """Taken back, or with its creation or its maker."""
    if name := instance.file.name:
        forget_files([name])
