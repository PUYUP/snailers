"""
Live sessions: making a creation while others can follow along (no video).

Starting a session creates a draft creation (not published, so not in the feed). While
live, the maker sets a short status, may add timeline photos and notes, and uses
materials as usual (those show in the timeline too, from the usage ledger). Finishing
publishes the creation; cancelling ends the session and keeps the draft.
"""

import uuid

from django.conf import settings
from django.db import models
from django.db.models import Q

from apps.collection.models import Item


class LiveSession(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="live_sessions"
    )
    creation = models.OneToOneField(Item, on_delete=models.CASCADE, related_name="live_session")
    status = models.CharField(max_length=140, blank=True, help_text="What I'm doing right now.")
    started_at = models.DateTimeField(auto_now_add=True, db_index=True)
    ended_at = models.DateTimeField(null=True, blank=True, db_index=True)
    finished = models.BooleanField(default=False, help_text="Ended by publishing (not cancelled).")
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["owner"], condition=Q(ended_at__isnull=True), name="live_one_active"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.creation} ({'live' if self.ended_at is None else 'ended'})"

    @property
    def is_live(self) -> bool:
        return self.ended_at is None


class LiveUpdate(models.Model):
    """A timeline entry the maker added: a photo and/or a note."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    session = models.ForeignKey(LiveSession, on_delete=models.CASCADE, related_name="updates")
    note = models.CharField(max_length=500, blank=True)
    image = models.ImageField(upload_to="live/", blank=True)
    thumbnail = models.ImageField(upload_to="live/", blank=True)
    aspect_ratio = models.FloatField(default=1.0, help_text="Width / height.")
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ["created_at"]

    def __str__(self) -> str:
        return self.note or "photo"
