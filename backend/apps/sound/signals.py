from typing import Any

from django.db.models.signals import post_delete
from django.dispatch import receiver

from apps.core.media import forget_files
from apps.sound.models import Kept, Share


@receiver(post_delete, sender=Share)
@receiver(post_delete, sender=Kept)
def sound_removed(sender: Any, instance: Share | Kept, **kwargs: Any) -> None:
    """Taken back, thrown away, or gone with its creation or its maker."""
    if name := instance.file.name:
        forget_files([name])
