"""Keeps timelines in step with the creation: materials used (or taken back) while live
are told to the watchers, and a photo removed from the creation leaves the timeline."""

from typing import Any

from django.db.models.signals import post_delete
from django.dispatch import receiver

from apps.collection.models import ItemPhoto
from apps.collection.signals import materials_changed
from apps.core.media import forget_files
from apps.live import realtime
from apps.live.models import LiveSession, LiveUpdate, LiveVideo


@receiver(materials_changed)
def materials_told(sender: Any, creation_id: Any, **kwargs: Any) -> None:
    session = LiveSession.objects.filter(creation_id=creation_id, ended_at__isnull=True).first()
    if session is not None:
        realtime.announce(session.pk)


@receiver(post_delete, sender=ItemPhoto)
def photo_removed(sender: type[ItemPhoto], instance: ItemPhoto, **kwargs: Any) -> None:
    """A finished session's photos share their files with the creation's: without the
    file there's no photo to show. What was written with it stays."""
    if not instance.image.name:
        return
    shown = LiveUpdate.objects.filter(session__creation_id=instance.item_id)
    for update in shown.filter(image=instance.image.name):
        if update.note or update.video_ms is not None:
            update.image = update.thumbnail = ""
            update.save(update_fields=["image", "thumbnail"])
        else:
            update.delete()


@receiver(post_delete, sender=LiveVideo)
def video_removed(sender: type[LiveVideo], instance: LiveVideo, **kwargs: Any) -> None:
    """With its session, creation or maker."""
    if name := instance.file.name:
        forget_files([name])
