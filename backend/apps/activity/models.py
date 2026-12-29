"""
The activity stream shared by every hobby, like BuddyPress activity: one row per thing
someone did that others may follow, tagged with its module. Each hobby's feed is this
stream narrowed to its module.

Every activity is about one item (a journal page, a bonsai, a catch): who may see it is
read from that item when the stream is read, never copied here, so making the item
private, archiving it or a takedown removes its activities from every feed at once.
Modules write activities from their services, in the same transaction as the change.
"""

import uuid

from django.conf import settings
from django.db import models
from django.utils import timezone

from apps.collection.models import Item
from apps.live.models import LiveSession
from apps.modules.registry import Module


class Activity(models.Model):
    class Type(models.TextChoices):
        PUBLISHED = "published"  # a creation was finished and shown
        WENT_LIVE = "went_live"  # started making something in the open
        FINISHED_LIVE = "finished_live"  # a live session ended by publishing its creation
        # New in their drawer: `item` and the others in the payload's "items" (ids).
        SHOWED = "showed"

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    # No index of its own: another one starts with it.
    actor = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="activities",
        db_index=False,
    )
    module = models.CharField(max_length=32, choices=Module.choices)
    type = models.CharField(max_length=24, choices=Type.choices)
    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="activities")
    live_session = models.ForeignKey(
        LiveSession, on_delete=models.CASCADE, null=True, blank=True, related_name="activities"
    )
    payload = models.JSONField(default=dict, blank=True)
    occurred_at = models.DateTimeField(default=timezone.now)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name_plural = "activities"
        indexes = [
            models.Index(fields=["module", "-occurred_at"]),
            models.Index(fields=["actor", "-occurred_at"]),
        ]

    def __str__(self) -> str:
        return f"{self.type} {self.item_id}"
