"""
Live sessions: making a creation while others can follow along (no video).

Starting a session creates a draft creation (not published, so not in the feed). While
live, the maker sets a short status, may add timeline photos and notes, and uses
materials as usual (those show in the timeline too, from the usage ledger). Finishing
publishes the creation; cancelling ends the session and keeps the draft.
"""

import datetime as dt
import itertools
import uuid
from collections.abc import Iterable
from itertools import pairwise

from django.conf import settings
from django.db import models
from django.db.models import Q
from django.utils import timezone

from apps.collection.models import Item
from apps.modules.registry import Module

# A session left open overnight isn't a night of making: a pause counts for at most this long.
LONGEST_PAUSE = dt.timedelta(minutes=30)


def active_minutes(start: dt.datetime, end: dt.datetime, moments: Iterable[dt.datetime]) -> float:
    """The time really spent between two moments, going by when something happened."""
    during = sorted(at for at in moments if start < at < end)
    spent = (min(b - a, LONGEST_PAUSE) for a, b in pairwise([start, *during, end]))
    return sum(spent, dt.timedelta()).total_seconds() / 60


def all_along(start: dt.datetime, ms: int) -> list[dt.datetime]:
    """Moments of something that went on for `ms`, close enough for none of it to be a pause."""
    end = start + dt.timedelta(milliseconds=ms)
    steps = range((end - start) // LONGEST_PAUSE + 1)
    return [*(start + LONGEST_PAUSE * step for step in steps), end]


def pairs(parts: list[int] | None) -> list[tuple[int, int]]:
    """Of `LiveUpdate.video_parts`: when each part begins, and how long it is."""
    return list(itertools.batched(parts or [], 2, strict=False))  # type: ignore[arg-type]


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
    # When people who follow (almost) nobody yet were told about it; once at most.
    offered_at = models.DateTimeField(null=True, blank=True, editable=False)
    # Really spent on it: worked out when it ended, for the stats to add up.
    minutes = models.FloatField(null=True, editable=False)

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

    def active_minutes(self) -> float:
        """0 while it's still going."""
        if self.minutes is not None:
            return self.minutes
        if self.ended_at is None:
            return 0
        moments = [
            *(
                moment
                for at, ms, parts in self.updates.values_list(
                    "created_at", "video_ms", "video_parts"
                )
                for after, lasts in pairs(parts) or [(0, ms or 0)]
                for moment in all_along(at + dt.timedelta(milliseconds=after), lasts)
            ),
            *self.creation.materials_used.values_list("occurred_at", flat=True),
        ]
        return active_minutes(self.started_at, self.ended_at, moments)


class LiveVideo(models.Model):
    """The short video of a session (`film`), made when the maker asks for it."""

    class State(models.TextChoices):
        MAKING = "making"
        READY = "ready"
        FAILED = "failed"

    session = models.OneToOneField(LiveSession, on_delete=models.CASCADE, related_name="video")
    state = models.CharField(max_length=10, choices=State.choices, default=State.MAKING)
    file = models.FileField(upload_to="live/videos/", blank=True)
    # What it shows: another caption or photo since then means another video.
    made_from = models.CharField(max_length=64)
    asked_at = models.DateTimeField(default=timezone.now)

    def __str__(self) -> str:
        return f"{self.session}: {self.state}"


class VideoUse(models.Model):
    """A session made into a video, counted once however often it's made again. Stays when
    the session is deleted."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="video_uses"
    )
    session_id = models.UUIDField(unique=True)
    made_at = models.DateTimeField()

    class Meta:
        indexes = [models.Index(fields=["owner", "made_at"])]

    def __str__(self) -> str:
        return f"{self.owner}: {self.made_at:%Y-%m-%d}"


class LiveUpdate(models.Model):
    """A timeline entry the maker added: a photo and/or a note, or a video. Of a video only a
    still is here (`image`): the video itself stays on the maker's phone."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    session = models.ForeignKey(
        LiveSession, on_delete=models.CASCADE, related_name="updates", db_index=False
    )
    note = models.CharField(max_length=500, blank=True)
    image = models.ImageField(upload_to="live/", blank=True)
    thumbnail = models.ImageField(upload_to="live/", blank=True)
    aspect_ratio = models.FloatField(default=1.0, help_text="Width / height.")
    # When it was taken, which is before it arrives if the phone had no connection.
    created_at = models.DateTimeField(default=timezone.now)
    # So long is the video by now, its pauses left out; null for what isn't one.
    video_ms = models.PositiveIntegerField(null=True, blank=True)
    # Where it was paused: its parts one after the other, each when it begins (in milliseconds from
    # `created_at` on) and how long it is.
    video_parts = models.JSONField(null=True, blank=True)
    video_heard = models.BooleanField(
        default=False, db_default=False, help_text="It has its own sound."
    )
    video_going = models.BooleanField(
        default=False, db_default=False, help_text="It's still being recorded."
    )

    class Meta:
        ordering = ["created_at", "id"]
        indexes = [models.Index(fields=["session", "created_at"], name="live_timeline")]

    def __str__(self) -> str:
        return self.note or ("photo" if self.video_ms is None else "video")


class PlannedLive(models.Model):
    """A live session told of in advance. Always public: that's what it is for."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="planned_lives"
    )
    module = models.CharField(max_length=32, choices=Module.choices)
    name = models.CharField(max_length=200)
    starts_at = models.DateTimeField(db_index=True)
    # What came of it; null until they go live.
    session = models.OneToOneField(
        LiveSession, on_delete=models.CASCADE, null=True, blank=True, related_name="plan"
    )
    # When the maker was told that it's almost time.
    maker_told_at = models.DateTimeField(null=True, blank=True, editable=False)
    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self) -> str:
        return f"{self.name} ({self.starts_at:%Y-%m-%d %H:%M})"


class LiveReminder(models.Model):
    """Someone who wants to hear when a planned one starts."""

    plan = models.ForeignKey(PlannedLive, on_delete=models.CASCADE, related_name="reminders")
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["plan", "user"], name="live_reminder_once")]

    def __str__(self) -> str:
        return f"{self.user_id} for {self.plan_id}"


class LiveBell(models.Model):
    """Someone who wants to hear whenever this maker goes live, without following them."""

    maker = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["maker", "user"], name="live_bell_once")]

    def __str__(self) -> str:
        return f"{self.user_id} for {self.maker_id}"
