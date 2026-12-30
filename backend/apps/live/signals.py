"""Keeps timelines in step with the creation: materials used (or taken back) while live
are told to the watchers, and a photo removed from the creation leaves the timeline."""

from typing import Any

from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver

from apps.collection.models import ItemPhoto, Usage, UsageReversal
from apps.core.media import forget_files
from apps.live import realtime
from apps.live.models import LiveSession, LiveUpdate, LiveVideo


def _announce_for(creation_id: Any) -> None:
    session = LiveSession.objects.filter(creation_id=creation_id, ended_at__isnull=True).first()
    if session is not None:
        realtime.announce(session.pk)


@receiver(post_save, sender=Usage)
def usage_saved(sender: type[Usage], instance: Usage, created: bool, **kwargs: Any) -> None:
    if created:
        _announce_for(instance.creation_id)


@receiver(post_save, sender=UsageReversal)
def reversal_saved(
    sender: type[UsageReversal], instance: UsageReversal, created: bool, **kwargs: Any
) -> None:
    if created:
        _announce_for(instance.usage.creation_id)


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
