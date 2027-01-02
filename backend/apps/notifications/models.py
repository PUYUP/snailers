"""
Notifications shared by every hobby: one inbox per person, read on home (all of them) and
in each hobby (its own, `module`). Modules write them from their services, in the same
transaction as the change; push delivery to the person's devices follows the commit.
"""

import uuid

from django.conf import settings
from django.contrib.postgres.fields import ArrayField
from django.db import models

from apps.collection.models import Item
from apps.comments.models import Comment
from apps.live.models import LiveSession
from apps.modules.registry import Module


class Notification(models.Model):
    class Type(models.TextChoices):
        LIKED = "liked"  # someone liked my creation
        COLLECTED = "collected"  # someone collected my creation
        STICKERED = "stickered"  # someone put a sticker on my creation (payload: sticker)
        FOLLOWED = "followed"  # someone started following me (no module)
        COMMENTED = "commented"  # someone said something about my creation
        REPLIED = "replied"  # someone answered what I said
        MENTIONED = "mentioned"  # someone wrote my @handle in a comment
        COMMENT_LIKED = "comment_liked"  # someone liked what I said
        TAKEN_DOWN = "taken_down"  # a moderator removed my item or comment from public view
        FOLLOWING_PUBLISHED = "following_published"  # someone I follow published
        FOLLOWING_WENT_LIVE = "following_went_live"  # someone I follow went live
        FOLLOWING_PLANNED_LIVE = "following_planned_live"  # ... says when they will
        REMINDED_LIVE = "reminded_live"  # the planned one I asked for has started
        PLANNED_LIVE_OFF = "planned_live_off"  # ... won't happen
        PLANNED_LIVE_SOON = "planned_live_soon"  # my own planned one is almost due
        DISCOVERED_LIVE = "discovered_live"  # someone new to me is live (`discovery`)
        INVITED_LIVE = "invited_live"  # someone is live for chosen people, me too
        INVITED = "invited"  # someone shared something with chosen people, me too
        ASKED_IN = "asked_in"  # someone wants to see mine that's for chosen people
        # Of our own (`reminders`), and not about what someone did.
        MONTH_BOOK = "month_book"  # my book of last month can be looked at (payload: month)
        THIS_WEEK = "this_week"  # this week's challenge (payload: tag)

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    # No index of its own: another one starts with it.
    recipient = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="notifications",
        db_index=False,
    )
    # Who did it; null when it's no one in particular (a moderator).
    actor = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, null=True, blank=True, related_name="+"
    )
    # The hobby it belongs to; empty for what isn't about one (a new follower).
    module = models.CharField(max_length=32, choices=Module.choices, blank=True)
    type = models.CharField(max_length=24, choices=Type.choices)
    item = models.ForeignKey(
        Item, on_delete=models.CASCADE, null=True, blank=True, related_name="notifications"
    )
    live_session = models.ForeignKey(
        LiveSession, on_delete=models.CASCADE, null=True, blank=True, related_name="+"
    )
    comment = models.ForeignKey(
        Comment, on_delete=models.CASCADE, null=True, blank=True, related_name="+"
    )
    payload = models.JSONField(default=dict, blank=True)
    read_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        indexes = [
            models.Index(fields=["recipient", "-created_at"]),
            models.Index(
                fields=["recipient", "module"],
                condition=models.Q(read_at__isnull=True),
                name="notifications_unread_idx",
            ),
        ]

    def __str__(self) -> str:
        return f"{self.type} for {self.recipient_id}"


class Device(models.Model):
    """A phone that receives push notifications (an FCM registration token)."""

    class Platform(models.TextChoices):
        ANDROID = "android"
        IOS = "ios"
        WEB = "web"

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="devices"
    )
    token = models.CharField(max_length=512, unique=True)
    platform = models.CharField(max_length=16, choices=Platform.choices)
    # Which hobby's app it is (each app has its own token); pushes go to the matching app.
    app = models.CharField(max_length=32, choices=Module.choices, blank=True)
    # Its clock, so nothing we choose to send ourselves arrives at night.
    utc_offset = models.SmallIntegerField(null=True, blank=True, help_text="Minutes.")
    # What the app there speaks: its pushes do as well.
    language = models.CharField(max_length=8, default="en", db_default="en")
    # The app there knows our own reminders, and has the switch to turn them off.
    reminds = models.BooleanField(default=False, db_default=False)
    created_at = models.DateTimeField(auto_now_add=True)
    last_seen_at = models.DateTimeField(auto_now=True)

    def __str__(self) -> str:
        return f"{self.platform} device of {self.user_id}"


class WritingReminder(models.Model):
    """ "Time to write", at an hour of their own (`writing`). One for each hobby's app."""

    # No index of its own: the constraint starts with it.
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="writing_reminders",
        db_index=False,
    )
    app = models.CharField(max_length=32, choices=Module.choices)
    at = models.TimeField()  # by their own clock
    days = ArrayField(models.PositiveSmallIntegerField(), size=7)  # 1 is Monday
    # Whose clock: the name of the time zone, or without one how far it's ahead.
    zone = models.CharField(max_length=64, blank=True)
    utc_offset = models.SmallIntegerField(default=0, help_text="Minutes.")
    unless_written = models.BooleanField(
        default=False, db_default=False, help_text="Not on a day they wrote already."
    )
    # When it's told next; null while it's off.
    next_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["user", "app"], name="writing_reminder_of_app")
        ]
        indexes = [
            models.Index(
                fields=["next_at"],
                condition=models.Q(next_at__isnull=False),
                name="writing_reminder_due",
            )
        ]

    def __str__(self) -> str:
        return f"{self.at:%H:%M} for {self.user_id}"

    @property
    def enabled(self) -> bool:
        return self.next_at is not None


class NotificationSettings(models.Model):
    """What may ring someone's phones. The inbox keeps everything either way, but for
    `discover` and `reminders`: what's off there isn't looked for at all."""

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        primary_key=True,
        related_name="notification_settings",
    )
    live = models.BooleanField(default=True)
    discover = models.BooleanField(default=True)
    published = models.BooleanField(default=True)
    reactions = models.BooleanField(default=True)
    comments = models.BooleanField(default=True, db_default=True)
    followers = models.BooleanField(default=True)
    # Off, there aren't any: these are nothing but a word on the phone.
    reminders = models.BooleanField(default=True, db_default=True)

    def __str__(self) -> str:
        return f"of {self.user_id}"
