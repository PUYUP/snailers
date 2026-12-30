from typing import Any

from rest_framework import serializers

from apps.core.media import signed_url
from apps.video.models import TITLE_LENGTH, KeptVideo

AN_HOUR = 60 * 60 * 1000
MAX_BYTES = 1024 * 1024 * 1024


class VideoStartSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(help_text="The id the app gave the piece.")
    size = serializers.IntegerField(min_value=8, max_value=MAX_BYTES)
    ms = serializers.IntegerField(min_value=1, max_value=AN_HOUR)


class VideoAddressSerializer(serializers.Serializer[Any]):
    url = serializers.URLField(
        allow_null=True, help_text="PUT it here, as video/mp4. Null: it's here already."
    )
    token = serializers.CharField(allow_null=True, help_text="For `cloud/claim/`.")


class VideoClaimSerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=1000)
    session = serializers.UUIDField(help_text="The live session.")
    take = serializers.UUIDField(help_text="The video it's a piece of: the id of its moment.")
    title = serializers.CharField(max_length=TITLE_LENGTH, allow_blank=True)
    began = serializers.IntegerField(
        min_value=0, max_value=1 << 52, help_text="Milliseconds since 1970."
    )
    heard = serializers.BooleanField(help_text="It has its own sound.")


class KeptVideoSerializer(serializers.ModelSerializer[KeptVideo]):
    class Meta:
        model = KeptVideo
        fields = ("id", "session", "take", "title", "began", "ms", "heard", "size")


class VideoCloudSerializer(serializers.Serializer[Any]):
    used_ms = serializers.IntegerField(help_text="How long all of them are together.")
    most_ms = serializers.IntegerField(help_text="How long they can be.")
    pieces = KeptVideoSerializer(many=True)
    next = serializers.UUIDField(allow_null=True, help_text="For `after`; null: no more.")


class WholeVideoSerializer(KeptVideoSerializer):
    url = serializers.SerializerMethodField(help_text="Signed, for a few hours.")

    class Meta(KeptVideoSerializer.Meta):
        fields = (*KeptVideoSerializer.Meta.fields, "url")  # type: ignore[assignment]

    def get_url(self, one: KeptVideo) -> str:
        return signed_url(one.file, self.context.get("request")) or ""


class KeptTakeSerializer(serializers.Serializer[Any]):
    pieces = WholeVideoSerializer(many=True, help_text="The oldest first.")
