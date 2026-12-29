import base64
import binascii
from typing import Any

from rest_framework import serializers

from apps.journal.codec import KINDS, MAX_THINGS
from apps.journal.models import KEY_LENGTH, Made
from apps.journal.pictures import AT_ONCE, ENDINGS, MAX_BYTES
from apps.journal.recordings import MAX_PIECE, MOST_PICTURES

NAME = r"^[A-Za-z0-9_]+$"  # it's the name of a file on the phone


class ChangeSerializer(serializers.Serializer[Any]):
    # Not an enum: a newer server may tell of kinds this app doesn't know, which it skips.
    kind = serializers.CharField(help_text=f"{', '.join(KINDS)}, picture or page.")
    key = serializers.CharField(help_text="The id the app gave it.")
    revision = serializers.IntegerField(help_text="When it last changed.")
    removed = serializers.BooleanField()
    data = serializers.DictField(  # type: ignore[assignment]
        help_text="As the app keeps it. Empty for a page: get that by itself."
    )


class ChangesSerializer(serializers.Serializer[Any]):
    changes = ChangeSerializer(many=True)
    revision = serializers.IntegerField(help_text="Ask for what's after this the next time.")
    more = serializers.BooleanField(help_text="There's more after `revision` already.")


class KeepSerializer(serializers.Serializer[Any]):
    kind = serializers.CharField(help_text=f"{', '.join(KINDS)}; or page, to tear it out.")
    key = serializers.CharField(max_length=KEY_LENGTH)
    base = serializers.IntegerField(
        min_value=0, help_text="The revision this change was made on; 0 for something new."
    )
    removed = serializers.BooleanField(default=False)
    data = serializers.DictField(required=False)  # type: ignore[assignment]

    def validate_kind(self, kind: str) -> str:
        if kind != "page" and kind not in KINDS:
            raise serializers.ValidationError("Not known here.")
        return kind


class KeepAllSerializer(serializers.Serializer[Any]):
    changes = KeepSerializer(many=True, max_length=200)  # type: ignore[call-arg]


class KeptSerializer(ChangeSerializer):
    saved = serializers.BooleanField(
        help_text="False: it changed here since `base`, and this is how it is now."
    )


class KeptAllSerializer(serializers.Serializer[Any]):
    changes = KeptSerializer(many=True)


class PageSerializer(serializers.Serializer[Any]):
    key = serializers.CharField()
    revision = serializers.IntegerField()
    paper = serializers.DictField()
    things = serializers.ListField(
        child=serializers.DictField(), help_text="From the lowest to the topmost."
    )


class PagesSerializer(serializers.Serializer[Any]):
    pages = PageSerializer(many=True, help_text="As many as go in one answer: ask on for the rest.")
    missing = serializers.ListField(
        child=serializers.CharField(), help_text="Those with nothing on them yet, or torn out."
    )


class PageWriteSerializer(serializers.Serializer[Any]):
    base = serializers.IntegerField(
        min_value=0, help_text="The revision this change was made on; 0 for a new page."
    )
    paper = serializers.DictField()
    order = serializers.ListField(
        child=serializers.CharField(max_length=KEY_LENGTH),
        max_length=MAX_THINGS,
        help_text="The ids of all things on it, from the lowest to the topmost.",
    )
    things = serializers.ListField(
        child=serializers.DictField(),
        max_length=MAX_THINGS,
        help_text="Those that are new or changed.",
    )


class PageKeptSerializer(serializers.Serializer[Any]):
    key = serializers.CharField()
    revision = serializers.IntegerField()
    removed = serializers.BooleanField(help_text="It was torn out in the meantime.")
    saved = serializers.BooleanField()
    missing = serializers.ListField(
        child=serializers.CharField(),
        help_text="Things in `order` that aren't here: send the page again with them.",
    )


class UsedSerializer(serializers.Serializer[Any]):
    # Not an enum: a newer app may count kinds this one doesn't know, which it skips.
    kind = serializers.CharField(help_text="washi, sticker, stamp, pen, paper, font, ...")
    id = serializers.CharField(help_text="As the app knows it; of one's own it's any id.")
    amount = serializers.FloatField(
        allow_null=True, help_text="Millimetres of washi, else how many; null: just used."
    )


class ShownPageSerializer(serializers.Serializer[Any]):
    recorded = serializers.BooleanField(
        help_text="There's a recording of how it was made (`shown/{id}/recordings/{at}/`)."
    )
    minutes = serializers.IntegerField(
        help_text="Spent on it, without the pauses; 0 when that isn't known or shown."
    )
    making = serializers.URLField(
        allow_null=True,
        help_text="Its stages in one picture, 6 across and 4 down; null if they aren't shown.",
    )
    layout = serializers.DictField(
        help_text="`width`, `height` and `things`: empty frames where there's something on it, "
        "as the app keeps them. Empty: there's nothing to copy."
    )
    used = UsedSerializer(
        many=True, help_text="What it was made with; empty if that isn't for others to see."
    )
    swatches = serializers.URLField(
        allow_null=True,
        help_text="How those look, in one picture: squares, 8 across, in the order of `used`.",
    )


class ShownPagesSerializer(serializers.Serializer[Any]):
    pages = ShownPageSerializer(many=True)


class PictureSerializer(serializers.Serializer[Any]):
    name = serializers.RegexField(NAME, max_length=KEY_LENGTH)
    size = serializers.IntegerField(min_value=1, max_value=MAX_BYTES, help_text="In bytes.")
    content_type = serializers.RegexField(
        rf"^({'|'.join(ENDINGS)})$", help_text="image/png or image/jpeg, without any metadata."
    )


class PicturesSerializer(serializers.Serializer[Any]):
    pictures = PictureSerializer(many=True, max_length=AT_ONCE)  # type: ignore[call-arg]


class PictureAddressSerializer(serializers.Serializer[Any]):
    name = serializers.CharField()
    url = serializers.URLField(
        allow_null=True, help_text="PUT it here within 15 minutes. Null: it's here already."
    )
    token = serializers.CharField(allow_null=True, help_text="Tell this once it's there.")


class PictureAddressesSerializer(serializers.Serializer[Any]):
    pictures = PictureAddressSerializer(many=True)


class PictureTokensSerializer(serializers.Serializer[Any]):
    tokens = serializers.ListField(child=serializers.CharField(), max_length=AT_ONCE)


class PictureFileSerializer(serializers.Serializer[Any]):
    name = serializers.CharField()
    url = serializers.URLField()
    size = serializers.IntegerField()


class PictureFilesSerializer(serializers.Serializer[Any]):
    pictures = PictureFileSerializer(many=True)


class PieceSerializer(serializers.Serializer[Any]):
    key = serializers.CharField()
    data = serializers.SerializerMethodField(  # type: ignore[assignment]
        help_text="As the app sent it: JSON, gzipped, in base64."
    )

    def get_data(self, piece: dict[str, Any]) -> str:
        return base64.b64encode(piece["data"]).decode()


class RecordingSerializer(serializers.Serializer[Any]):
    pieces = PieceSerializer(many=True)
    pictures = PictureFileSerializer(many=True, help_text="All that are to be seen in them.")
    more = serializers.BooleanField(help_text="There are more after the last one of these.")


class PieceTimeSerializer(serializers.Serializer[Any]):
    key = serializers.CharField()
    seconds = serializers.IntegerField(help_text="Spent on the page, without the pauses.")


class TimesSerializer(serializers.Serializer[Any]):
    pieces = PieceTimeSerializer(many=True)


class RecordingWriteSerializer(serializers.Serializer[Any]):
    began = serializers.IntegerField(
        min_value=0, max_value=1 << 52, help_text="In milliseconds since 1970."
    )
    data = serializers.CharField(  # type: ignore[assignment]
        max_length=MAX_PIECE * 4 // 3 + 4, help_text="JSON, gzipped, in base64."
    )
    pictures = serializers.ListField(
        child=serializers.RegexField(NAME, max_length=KEY_LENGTH), max_length=MOST_PICTURES
    )

    def validate_data(self, data: str) -> bytes:
        try:
            return base64.b64decode(data, validate=True)
        except (binascii.Error, ValueError) as error:
            raise serializers.ValidationError("Not base64.") from error


class MadeSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(source="made.id")
    kind = serializers.ChoiceField(Made.Kind.choices, source="made.kind")
    key = serializers.CharField(source="made.key", help_text="What its maker's app calls it.")
    look = serializers.DictField(help_text="As the app of its maker keeps it.")
    pictures = PictureFileSerializer(many=True, help_text="Those that don't come with the app.")
    usable = serializers.BooleanField(source="made.usable", help_text="Others may take it.")
    taken = serializers.BooleanField(source="made.taken", help_text="I did.")
    times = serializers.SerializerMethodField(
        help_text="How many took it: only for its maker, otherwise null."
    )

    def get_times(self, one: dict[str, Any]) -> int | None:
        made = one["made"]
        return made.times if made.owner_id == self.context["request"].user.pk else None


class MadeCountSerializer(serializers.Serializer[Any]):
    kind = serializers.ChoiceField(Made.Kind.choices)
    count = serializers.IntegerField()


class MadeThingsSerializer(serializers.Serializer[Any]):
    things = MadeSerializer(many=True, help_text="A page of them, the newest there first.")
    next = serializers.CharField(allow_null=True, help_text="Where the next page begins.")
    counts = MadeCountSerializer(many=True, help_text="Of all there are, by kind.")


class ShownMadeSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    key = serializers.CharField()
    usable = serializers.BooleanField()
    times = serializers.IntegerField(help_text="How many took it.")


class ShownMadeThingsSerializer(serializers.Serializer[Any]):
    things = ShownMadeSerializer(many=True)


class ShowMadeSerializer(serializers.Serializer[Any]):
    kind = serializers.ChoiceField(Made.Kind.choices)
    key = serializers.CharField(max_length=KEY_LENGTH)
    usable = serializers.BooleanField(
        allow_null=True,
        help_text="Others may take it for their pages. Null: it's shown no longer.",
    )


class TakeSerializer(serializers.Serializer[Any]):
    key = serializers.RegexField(
        NAME, max_length=KEY_LENGTH, help_text="What my app calls it; ends with _took."
    )


class TakenSerializer(serializers.Serializer[Any]):
    key = serializers.CharField(help_text="What my app calls it.")
    handle = serializers.CharField(help_text="Who made it.")


class TakenThingsSerializer(serializers.Serializer[Any]):
    things = TakenSerializer(many=True)
