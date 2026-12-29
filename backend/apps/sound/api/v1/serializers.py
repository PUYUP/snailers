import base64
import binascii
from typing import Any

from rest_framework import serializers

from apps.core.media import signed_url
from apps.sound.handovers import MAX_BYTES
from apps.sound.models import Handover

A_DAY = 24 * 60 * 60 * 1000
MAX_LEVELS = 2 * 24 * 60 * 60 + 60  # two a second


class RoomSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    device = serializers.UUIDField(help_text="The phone that opened it.")
    title = serializers.CharField(help_text="What's being made.")
    ahead = serializers.IntegerField(
        help_text="Milliseconds to add to that phone's clock to get the one of the server."
    )


class RoomNowSerializer(serializers.Serializer[Any]):
    rooms = RoomSerializer(many=True, help_text="The one that's open, if there is one.")


class HandoverStartSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(help_text="The id the app gave the recording.")
    size = serializers.IntegerField(min_value=8, max_value=MAX_BYTES)


class HandoverAddressSerializer(serializers.Serializer[Any]):
    url = serializers.URLField(
        allow_null=True, help_text="PUT it here, as audio/mp4. Null: it's here already."
    )
    token = serializers.CharField(allow_null=True, help_text="For `handovers/kept/`.")


class HandoverKeptSerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=1000)
    room = serializers.UUIDField()
    began = serializers.IntegerField(
        min_value=0, max_value=1 << 52, help_text="By the main phone: milliseconds since 1970."
    )
    ms = serializers.IntegerField(min_value=0, max_value=A_DAY)
    total = serializers.IntegerField(
        min_value=1, max_value=10_000, help_text="How many recordings there are of this room."
    )
    levels = serializers.CharField(
        max_length=MAX_LEVELS * 4 // 3 + 4,
        allow_blank=True,
        help_text="How loud it was: a byte, twice a second, in base64.",
    )

    def validate_levels(self, levels: str) -> bytes:
        try:
            return base64.b64decode(levels, validate=True)
        except (binascii.Error, ValueError) as error:
            raise serializers.ValidationError("Not base64.") from error


class HandoverSerializer(serializers.ModelSerializer[Handover]):
    levels = serializers.SerializerMethodField()
    url = serializers.SerializerMethodField(help_text="Where to get it; null once it was taken.")
    taken = serializers.SerializerMethodField()

    class Meta:
        model = Handover
        fields = ("id", "room", "began", "ms", "total", "levels", "size", "url", "taken")

    def get_levels(self, one: Handover) -> str:
        return base64.b64encode(one.levels).decode()

    def get_url(self, one: Handover) -> str | None:
        return signed_url(one.file, self.context.get("request"))

    def get_taken(self, one: Handover) -> bool:
        return one.taken_at is not None


class HandoversSerializer(serializers.Serializer[Any]):
    handovers = HandoverSerializer(many=True)
    more = serializers.BooleanField(help_text="Others come once these are taken.")
