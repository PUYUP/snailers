from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.core.media import signed_url
from apps.feed.api.v1.serializers import AuthorSerializer
from apps.live.api.v1.serializers import LiveSessionSerializer
from apps.live.models import LiveSession
from apps.stats.api.v1.serializers import StatsSummarySerializer

MOST = 12  # photos of a replay


class HomePartSerializer(serializers.Serializer[Any]):
    count = serializers.IntegerField()
    photos = serializers.ListField(
        child=serializers.URLField(), help_text="Signed thumbnails, newest first, a few."
    )


class ReplaySerializer(serializers.Serializer[Any]):
    """A finished session to watch come together, photo by photo."""

    id = serializers.UUIDField()
    creation_id = serializers.UUIDField()
    name = serializers.CharField(source="creation.name")
    pack = serializers.CharField(source="creation.pack")
    author = AuthorSerializer(source="owner")
    minutes = serializers.SerializerMethodField(help_text="Time really spent on it.")
    photos = serializers.SerializerMethodField(
        help_text="From the first to the last (at most 12): signed thumbnails."
    )

    def get_minutes(self, session: LiveSession) -> int:
        return round(session.active_minutes())

    @extend_schema_field(serializers.ListField(child=serializers.URLField()))
    def get_photos(self, session: LiveSession) -> list[str | None]:
        photos = [update for update in session.updates.all() if update.image]
        if len(photos) > MOST:
            photos = [photos[round(i * (len(photos) - 1) / (MOST - 1))] for i in range(MOST)]
        request = self.context.get("request")
        return [signed_url(photo.thumbnail or photo.image, request) for photo in photos]


class HomeSerializer(serializers.Serializer[Any]):
    """A peek into each part of the app, for its home page."""

    materials = HomePartSerializer(help_text="Mine, in use.")
    tools = HomePartSerializer(help_text="Mine, in use.")
    creations = HomePartSerializer(help_text="Mine, finished.")
    feed_photos = serializers.ListField(
        child=serializers.URLField(),
        help_text="Newest in the feed, signed thumbnails; no sensitive ones.",
    )
    live = serializers.IntegerField(help_text="People live right now.")
    live_now = LiveSessionSerializer(
        many=True, help_text="Some of them, mine first; no sensitive ones."
    )
    replay = ReplaySerializer(
        many=True,
        help_text="While nobody is live: other people's that ended less than 4 hours ago, a few.",
    )
    been_live = serializers.BooleanField(help_text="I made something live before.")
    stats = StatsSummarySerializer()
