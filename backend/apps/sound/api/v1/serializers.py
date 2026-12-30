import base64
import binascii
import itertools
from typing import Any

from rest_framework import serializers

from apps.core.media import signed_url
from apps.sound.handovers import MAX_BYTES
from apps.sound.models import TITLE_LENGTH, Handover, Kept, Kind, Share
from apps.sound.shares import MAX_BYTES as MAX_SHARED
from apps.sound.shares import MOST_MS, MOST_PARTS

A_DAY = 24 * 60 * 60 * 1000
MAX_LEVELS = 2 * 24 * 60 * 60 + 60  # two a second


class LevelsField(serializers.CharField):
    """How loud it was: a byte, twice a second."""

    def __init__(self, **kwargs: Any) -> None:
        kwargs.setdefault("allow_blank", True)
        kwargs.setdefault("help_text", "How loud it was: a byte, twice a second, in base64.")
        super().__init__(**kwargs)

    def run_validation(self, data: Any = serializers.empty) -> Any:
        # An empty text never gets to `to_internal_value`: less than half a second was heard.
        return super().run_validation(data) or b""

    def to_internal_value(self, data: Any) -> Any:
        try:
            return base64.b64decode(super().to_internal_value(data), validate=True)
        except (binascii.Error, ValueError) as error:
            raise serializers.ValidationError("Not base64.") from error

    def to_representation(self, value: Any) -> str:
        return base64.b64encode(value).decode()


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
    levels = LevelsField(max_length=MAX_LEVELS * 4 // 3 + 4)


class HandoverSerializer(serializers.ModelSerializer[Handover]):
    levels = LevelsField()
    url = serializers.SerializerMethodField(help_text="Where to get it; null once it was taken.")
    taken = serializers.SerializerMethodField()

    class Meta:
        model = Handover
        fields = ("id", "room", "began", "ms", "total", "levels", "size", "url", "taken")

    def get_url(self, one: Handover) -> str | None:
        return signed_url(one.file, self.context.get("request"))

    def get_taken(self, one: Handover) -> bool:
        return one.taken_at is not None


class HandoversSerializer(serializers.Serializer[Any]):
    handovers = HandoverSerializer(many=True)
    more = serializers.BooleanField(help_text="Others come once these are taken.")


# ----------------------------------------------------------------- what others hear ----


class ShareStartSerializer(serializers.Serializer[Any]):
    size = serializers.IntegerField(min_value=8, max_value=MAX_SHARED)


class ShareAddressSerializer(serializers.Serializer[Any]):
    url = serializers.URLField(help_text="PUT it here, as audio/mp4.")
    token = serializers.CharField(help_text="For `shares/kept/`.")


class PartSerializer(serializers.Serializer[Any]):
    at = serializers.IntegerField(
        min_value=0, max_value=A_DAY, help_text="Where it begins in the file, in milliseconds."
    )
    began = serializers.IntegerField(
        min_value=0, max_value=1 << 52, help_text="When that was: milliseconds since 1970."
    )
    ms = serializers.IntegerField(min_value=1, max_value=A_DAY)


class ShareKeptSerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=1000)
    kind = serializers.ChoiceField(Kind.choices)
    about = serializers.CharField(max_length=80, help_text="The live session, or the page.")
    parts = PartSerializer(many=True, allow_empty=False)
    levels = LevelsField(max_length=4000)

    def validate_parts(self, parts: list[dict[str, int]]) -> list[dict[str, int]]:
        if len(parts) > MOST_PARTS or sum(part["ms"] for part in parts) > MOST_MS:
            raise serializers.ValidationError("Too much of it.")
        # A frame is 32 ms: that's how exactly they're cut.
        if any(a["at"] + a["ms"] > b["at"] + 64 for a, b in itertools.pairwise(parts)):
            raise serializers.ValidationError("One after the other.")
        return parts


class ShareSerializer(serializers.ModelSerializer[Share]):
    title = serializers.CharField(source="creation.name", help_text="What it's heard with.")

    class Meta:
        model = Share
        fields = ("kind", "about", "heard", "ms", "creation", "title", "changed_at")
        extra_kwargs = {"creation": {"help_text": "What it's heard with."}}


class SharesSerializer(serializers.Serializer[Any]):
    limit = serializers.IntegerField(
        allow_null=True, help_text="Creations a month to share excerpts of; null: all."
    )
    used = serializers.IntegerField()
    renews_at = serializers.DateTimeField()
    counted = serializers.ListField(
        child=serializers.CharField(),
        help_text="Sessions and pages that can be shared also when that's used up; empty "
        "without a limit.",
    )
    shares = ShareSerializer(many=True, help_text="Mine, the last ones first.")
    next = serializers.IntegerField(allow_null=True, help_text="For `after`; null: no more.")


class HeardPartSerializer(PartSerializer):
    url = serializers.URLField(help_text="Signed; several parts can be in one file.")
    file = serializers.CharField(help_text="The same for parts of the same file.")


class HeardSoundSerializer(serializers.Serializer[Any]):
    page = serializers.IntegerField(help_text="Of which page of the post; 0 when made live.")
    heard = serializers.ChoiceField(Share.Heard.choices)
    ms = serializers.IntegerField()
    levels = LevelsField(help_text="Of all parts, one behind the other.")
    parts = HeardPartSerializer(many=True)


class HeardWithSerializer(serializers.Serializer[Any]):
    sounds = HeardSoundSerializer(many=True)


# ----------------------------------------------------------- whole ones, in the cloud ----


class KeptStartSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(help_text="The id the app gave the recording.")
    size = serializers.IntegerField(min_value=8, max_value=MAX_BYTES)
    ms = serializers.IntegerField(min_value=1, max_value=A_DAY)


class KeptAddressSerializer(serializers.Serializer[Any]):
    url = serializers.URLField(
        allow_null=True, help_text="PUT it here, as audio/mp4. Null: it's here already."
    )
    token = serializers.CharField(allow_null=True, help_text="For `cloud/claim/`.")


class KeptClaimSerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=1000)
    kind = serializers.ChoiceField(Kind.choices)
    about = serializers.CharField(max_length=80, help_text="The live session, or the page.")
    title = serializers.CharField(max_length=TITLE_LENGTH, allow_blank=True)
    began = serializers.IntegerField(
        min_value=0, max_value=1 << 52, help_text="Milliseconds since 1970."
    )
    levels = LevelsField(max_length=MAX_LEVELS * 4 // 3 + 4)


class KeptSoundSerializer(serializers.ModelSerializer[Kept]):
    class Meta:
        model = Kept
        fields = ("id", "kind", "about", "title", "began", "ms", "size")


class CloudSerializer(serializers.Serializer[Any]):
    used_ms = serializers.IntegerField(help_text="How long all of them are together.")
    most_ms = serializers.IntegerField(help_text="How long they can be.")
    pieces = KeptSoundSerializer(
        many=True, help_text="Without how loud they were: `cloud/{kind}/…`."
    )
    next = serializers.UUIDField(allow_null=True, help_text="For `after`; null: no more.")


class WholeSoundSerializer(KeptSoundSerializer):
    levels = LevelsField()
    url = serializers.SerializerMethodField(help_text="Signed, for a few hours.")

    class Meta(KeptSoundSerializer.Meta):
        fields = (*KeptSoundSerializer.Meta.fields, "levels", "url")  # type: ignore[assignment]

    def get_url(self, one: Kept) -> str:
        return signed_url(one.file, self.context.get("request")) or ""


class CloudRecordingSerializer(serializers.Serializer[Any]):
    pieces = WholeSoundSerializer(many=True, help_text="The oldest first.")


class ShareFullSerializer(serializers.Serializer[Any]):
    kind = serializers.ChoiceField(Kind.choices)
    about = serializers.CharField(max_length=80, help_text="The live session, or the page.")
    pieces = serializers.ListField(
        child=serializers.UUIDField(),
        allow_empty=False,
        max_length=1000,
        help_text="All of it that's to be heard; it has to be in the cloud.",
    )
