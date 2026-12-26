from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.activity.models import Activity
from apps.collection.models import Item
from apps.core.media import signed_url
from apps.feed import queries as feed
from apps.feed.api.v1.serializers import (
    AuthorSerializer,
    DrawerItemSerializer,
    FeedItemSerializer,
)
from apps.modules.registry import Module


class ActivitySerializer(serializers.Serializer[Any]):
    """One entry of a hobby's feed. `creation` is always there; for `went_live` it is
    still unpublished (no reactions yet) and the `live_*` fields describe the session."""

    id = serializers.UUIDField()
    type = serializers.ChoiceField(Activity.Type.choices)
    module = serializers.ChoiceField(Module.choices)
    actor = AuthorSerializer()
    occurred_at = serializers.DateTimeField()
    creation = FeedItemSerializer(source="item")
    shown = serializers.SerializerMethodField(
        help_text="`showed`: what's new in their drawer, as far as I may see it."
    )
    live_session_id = serializers.UUIDField(allow_null=True)
    is_live = serializers.SerializerMethodField(help_text="The session is still going.")
    live_status = serializers.SerializerMethodField(help_text="What they're doing right now.")
    live_seconds = serializers.SerializerMethodField(
        help_text="How long the session took. Null while it's still going, or without one."
    )
    live_cover = serializers.SerializerMethodField(help_text="Latest timeline photo, signed.")

    @extend_schema_field(DrawerItemSerializer(many=True))
    def get_shown(self, activity: Activity) -> list[dict[str, Any]]:
        if activity.type != Activity.Type.SHOWED:
            return []
        ids = activity.payload.get("items", [])
        viewer = self.context["request"].user
        items = feed.reachable_gear(viewer).filter(
            pk__in=ids, owner=activity.actor_id, visibility=Item.Visibility.PUBLIC
        )
        # The ones with something to see come first.
        shown = sorted(items.prefetch_related("photos"), key=lambda item: not item.photos.all())
        return list(DrawerItemSerializer(shown, many=True, context=self.context).data)

    @extend_schema_field(serializers.BooleanField())
    def get_is_live(self, activity: Activity) -> bool:
        return activity.live_session is not None and activity.live_session.is_live

    @extend_schema_field(serializers.CharField())
    def get_live_status(self, activity: Activity) -> str:
        return activity.live_session.status if activity.live_session else ""

    @extend_schema_field(serializers.IntegerField(allow_null=True))
    def get_live_seconds(self, activity: Activity) -> int | None:
        session = activity.live_session
        if session is None or session.ended_at is None:
            return None
        return int((session.ended_at - session.started_at).total_seconds())

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_live_cover(self, activity: Activity) -> str | None:
        if activity.live_session is None:
            return None
        photos = [u for u in activity.live_session.updates.all() if u.image]
        if not photos:
            return None
        latest = photos[-1]
        return signed_url(latest.thumbnail or latest.image, self.context.get("request"))
