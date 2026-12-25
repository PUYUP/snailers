from typing import Any

from rest_framework import serializers

from apps.core.uploads import MAX_BYTES, MAX_THUMBNAIL_BYTES


class UploadCreateSerializer(serializers.Serializer[Any]):
    size = serializers.IntegerField(
        min_value=1, max_value=MAX_BYTES, help_text="Of the photo, in bytes."
    )
    thumbnail_size = serializers.IntegerField(min_value=1, max_value=MAX_THUMBNAIL_BYTES)


class UploadSerializer(serializers.Serializer[Any]):
    photo = serializers.CharField(help_text="Names it once both files are there. Works once.")
    photo_url = serializers.URLField(
        help_text="PUT it here, with `Content-Type: image/jpeg`, within 15 minutes."
    )
    thumbnail_url = serializers.URLField(help_text="The same, for its thumbnail.")
