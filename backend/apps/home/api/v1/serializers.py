from typing import Any

from rest_framework import serializers

from apps.stats.api.v1.serializers import StatsSummarySerializer


class HomePartSerializer(serializers.Serializer[Any]):
    count = serializers.IntegerField()
    photos = serializers.ListField(
        child=serializers.URLField(), help_text="Signed thumbnails, newest first, a few."
    )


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
    been_live = serializers.BooleanField(help_text="I made something live before.")
    stats = StatsSummarySerializer()
