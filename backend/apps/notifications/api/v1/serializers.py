import datetime as dt
from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.core.api.timed import ClientTimed
from apps.core.media import signed_url
from apps.feed.api.v1.serializers import profile_of
from apps.modules.registry import Module
from apps.notifications import texts, writing
from apps.notifications.models import (
    Device,
    Notification,
    NotificationSettings,
    WritingReminder,
)


class NotificationSerializer(serializers.Serializer[Any]):
    """Flat on purpose: who did it and what it's about may both be missing."""

    id = serializers.UUIDField()
    type = serializers.ChoiceField(Notification.Type.choices)
    module = serializers.SerializerMethodField(
        help_text=f"The hobby ({', '.join(Module.values)}), or null when about none."
    )
    text = serializers.SerializerMethodField(help_text="The sentence to show (also pushed).")
    actor_name = serializers.SerializerMethodField(allow_null=True)
    actor_handle = serializers.SerializerMethodField(allow_null=True)
    actor_avatar = serializers.SerializerMethodField(allow_null=True)
    item_id = serializers.UUIDField(allow_null=True)
    item_name = serializers.CharField(source="item.name", allow_null=True, default=None)
    item_mine = serializers.SerializerMethodField(help_text="The item is the reader's own.")
    item_page = serializers.SerializerMethodField(
        help_text="The item is a page of a digital journal: it opens in the feed, also mine."
    )
    item_thumbnail = serializers.SerializerMethodField(
        help_text="Its cover, signed. Null without one, or when it's marked sensitive."
    )
    live_session_id = serializers.UUIDField(allow_null=True)
    comment_id = serializers.UUIDField(allow_null=True, help_text="What was said, or liked.")
    month = serializers.SerializerMethodField(
        help_text="Of a month_book: whose book it is, like 2026-11."
    )
    tag = serializers.SerializerMethodField(help_text="Of a this_week: its hashtag.")
    read = serializers.SerializerMethodField()
    created_at = serializers.DateTimeField()

    @extend_schema_field(serializers.CharField(allow_null=True))
    def get_module(self, notification: Notification) -> str | None:
        return notification.module or None

    def get_text(self, notification: Notification) -> str:
        return texts.sentence(notification)

    def get_actor_name(self, notification: Notification) -> str | None:
        return texts.actor_name(notification) if notification.actor else None

    def get_actor_handle(self, notification: Notification) -> str | None:
        profile = profile_of(notification.actor) if notification.actor else None
        return profile.handle if profile else None

    def get_actor_avatar(self, notification: Notification) -> str | None:
        profile = profile_of(notification.actor) if notification.actor else None
        return signed_url(profile.avatar, self.context.get("request")) if profile else None

    def get_item_mine(self, notification: Notification) -> bool:
        return notification.item is not None and (
            notification.item.owner_id == notification.recipient_id
        )

    def get_item_page(self, notification: Notification) -> bool:
        return texts.is_page(notification)

    @extend_schema_field(serializers.CharField(allow_null=True))
    def get_item_thumbnail(self, notification: Notification) -> str | None:
        item = notification.item
        photo = next(iter(item.photos.all()), None) if item and not item.sensitive else None
        if photo is None:
            return None
        return signed_url(photo.thumbnail or photo.image, self.context.get("request"))

    @extend_schema_field(serializers.CharField(allow_null=True))
    def get_month(self, notification: Notification) -> str | None:
        return notification.payload.get("month")

    @extend_schema_field(serializers.CharField(allow_null=True))
    def get_tag(self, notification: Notification) -> str | None:
        return notification.payload.get("tag")

    def get_read(self, notification: Notification) -> bool:
        return notification.read_at is not None


class ModuleCountSerializer(serializers.Serializer[Any]):
    module = serializers.ChoiceField(Module.choices)
    count = serializers.IntegerField()


class UnreadCountSerializer(serializers.Serializer[Any]):
    count = serializers.IntegerField(
        help_text="Unread in this app's inbox (X-Snailog-App), or all without the header."
    )
    modules = ModuleCountSerializer(many=True, help_text="Unread per hobby (non-zero only).")


class MarkReadSerializer(ClientTimed):
    """`occurred_at`: with no ids, what came after it stays unread."""

    ids = serializers.ListField(
        child=serializers.UUIDField(),
        required=False,
        max_length=1000,
        help_text="These; omit for all.",
    )
    module = serializers.ChoiceField(
        Module.choices, required=False, help_text="Only this hobby's (with no ids)."
    )


class TimeZoneField(serializers.CharField):
    """A name we don't know doesn't matter: `utc_offset` is there as well."""

    def __init__(self, **more: Any) -> None:
        super().__init__(
            required=False,
            allow_blank=True,
            max_length=64,
            help_text="Where the phone is, like Asia/Jakarta.",
            **more,
        )


class DeviceSerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=512, help_text="The FCM registration token.")
    platform = serializers.ChoiceField(Device.Platform.choices)
    utc_offset = serializers.IntegerField(
        required=False,
        min_value=-12 * 60,
        max_value=14 * 60,
        help_text="The phone's clock, in minutes ahead of UTC.",
    )
    reminds = serializers.BooleanField(
        required=False,
        default=False,
        help_text="This app opens our own reminders (month_book, this_week), and has the switch"
        " for them.",
    )
    zone = TimeZoneField()


class WritingReminderSerializer(serializers.Serializer[Any]):
    """ "Time to write", on my phones with this app."""

    enabled = serializers.BooleanField()
    time = serializers.TimeField(
        source="at", format="%H:%M", input_formats=["%H:%M"], help_text="By my clock, like 20:30."
    )
    days = serializers.ListField(
        child=serializers.IntegerField(min_value=1, max_value=7),
        min_length=1,
        max_length=7,
        help_text="1 is Monday, 7 is Sunday.",
    )
    unless_written = serializers.BooleanField(help_text="Not on a day I wrote already.")
    next_at = serializers.SerializerMethodField(help_text="Null while it's off.")

    def get_next_at(self, mine: WritingReminder) -> dt.datetime | None:
        return writing.rings_at(mine)


class ChooseWritingReminderSerializer(WritingReminderSerializer):
    next_at = None  # type: ignore[assignment]
    unless_written = serializers.BooleanField(default=False)
    zone = TimeZoneField()
    utc_offset = serializers.IntegerField(
        required=False,
        min_value=-12 * 60,
        max_value=14 * 60,
        help_text="The phone's clock, in minutes ahead of UTC.",
    )


class DeviceTokenSerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=512)


class NotificationSettingsSerializer(serializers.ModelSerializer[NotificationSettings]):
    """What may ring my phones; the inbox keeps everything."""

    class Meta:
        model = NotificationSettings
        fields = (
            "live",
            "discover",
            "published",
            "comments",
            "reactions",
            "followers",
            "reminders",
        )
        extra_kwargs = {
            "live": {"help_text": "Makers I follow, and what I asked to be reminded of."},
            "discover": {"help_text": "Someone new is live, once a day at most."},
            "published": {"help_text": "New creations of makers I follow."},
            "comments": {"help_text": "On what I share, replies to me, and my @handle in one."},
            "reactions": {"help_text": "Likes, collects and stickers."},
            "followers": {"help_text": "Someone started following me."},
            "reminders": {
                "help_text": "Last month's book, this week's challenge: once a week at most."
            },
        }
