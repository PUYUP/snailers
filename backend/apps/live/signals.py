"""Materials used (or taken back) while live show in the timeline: tell the watchers."""

from typing import Any

from django.db.models.signals import post_save
from django.dispatch import receiver

from apps.collection.models import Usage, UsageReversal
from apps.live import realtime
from apps.live.models import LiveSession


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
