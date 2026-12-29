"""
Read serializers describe what the API returns; *Input serializers validate requests
and hand plain data to `apps.collection.services` (which does all writing).

Create inputs accept an optional client-generated `id` (UUIDv7): what comes a second time is
answered with 409, so the app can send again what it did without a connection and never has it
twice. `occurred_at` says when that was, and `late` that it's told only now (`services`).

Pictures of the owner's own things come with a name after the `#`: an address is good for some
hours, the name always means the same picture. The app keeps it under that name.
"""

import datetime as dt
from typing import Any, cast

from django.core.exceptions import ValidationError as DjangoValidationError
from django.core.validators import URLValidator, slug_re
from django.utils import timezone
from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection import queries
from apps.collection.models import (
    Item,
    ItemEvent,
    ItemPart,
    ItemPhoto,
    Lot,
    StockMovement,
    Usage,
)
from apps.collection.sharing import share_url
from apps.core.media import signed_url
from apps.modules.registry import DEFAULT as DEFAULT_MODULE
from apps.modules.registry import Module

# ------------------------------------------------------------------------------ read ----


class ItemRefSerializer(serializers.ModelSerializer[Item]):
    thumbnail = serializers.SerializerMethodField(
        help_text="Signed URL of the cover photo's small version; null without one."
    )

    class Meta:
        model = Item
        fields = ("id", "name", "kind", "unit", "thumbnail")

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_thumbnail(self, item: Item) -> str | None:
        cover = next(iter(item.photos.all()), None)
        if cover is None:
            return None
        return signed_url(cover.thumbnail or cover.image, self.context.get("request"), named=True)


class ItemPartSerializer(serializers.ModelSerializer[ItemPart]):
    class Meta:
        model = ItemPart
        fields = ("id", "name", "per_unit", "quantity", "is_default")


class LotSerializer(serializers.ModelSerializer[Lot]):
    place_url = serializers.CharField(help_text="Shop link, or empty.")

    class Meta:
        model = Lot
        fields = (
            "id",
            "units",
            "acquired_on",
            "unit_price",
            "currency",
            "place",
            "place_url",
            "reason",
            "notes",
            "created_at",
        )


class PhotoSerializer(serializers.ModelSerializer[ItemPhoto]):
    image = serializers.SerializerMethodField(help_text="Signed URL; expires within hours.")
    thumbnail = serializers.SerializerMethodField(help_text="Signed URL of a small version.")

    class Meta:
        model = ItemPhoto
        fields = (
            "id",
            "image",
            "thumbnail",
            "aspect_ratio",
            "caption",
            "position",
            "created_at",
        )

    def get_image(self, photo: ItemPhoto) -> str:
        return signed_url(photo.image, self.context.get("request"), named=True) or ""

    def get_thumbnail(self, photo: ItemPhoto) -> str:
        small = photo.thumbnail or photo.image
        return signed_url(small, self.context.get("request"), named=True) or ""


class ItemSerializer(serializers.ModelSerializer[Item]):
    tags = serializers.SerializerMethodField()
    parts = ItemPartSerializer(many=True)
    cover_photo = serializers.SerializerMethodField(help_text="Signed thumbnail URL.")
    cover_aspect_ratio = serializers.SerializerMethodField(
        help_text="Width / height of the cover photo; null without one."
    )
    archived = serializers.SerializerMethodField()
    share_url = serializers.SerializerMethodField(
        help_text="Public page for unlisted/public items; null while private."
    )

    days_left = serializers.SerializerMethodField(
        help_text="Materials that run out soon at the pace they're used: in about how many "
        "days. Null for all others."
    )
    times_used = serializers.IntegerField(help_text="Usages in creations, not counting undone.")
    pack = serializers.CharField(
        help_text="Creations: the washi pack it wears; empty for the everyday one."
    )
    live_session_id = serializers.SerializerMethodField(
        help_text="The live session this creation was made in; null if it wasn't."
    )

    class Meta:
        model = Item
        fields: tuple[str, ...] = (
            "id",
            "module",
            "kind",
            "name",
            "description",
            "unit",
            "status",
            "visibility",
            "shared_acquisition_fields",
            "tags",
            "parts",
            "cover_photo",
            "cover_aspect_ratio",
            "archived",
            "sensitive",
            "published_at",
            "pack",
            "buy_again",
            "days_left",
            "times_used",
            "live_session_id",
            "share_url",
            "created_at",
            "updated_at",
        )

    def get_tags(self, item: Item) -> list[str]:
        return [tag.name for tag in item.tags.all()]

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_cover_photo(self, item: Item) -> str | None:
        photos = list(item.photos.all())
        if not photos:
            return None
        cover = photos[0].thumbnail or photos[0].image
        return signed_url(cover, self.context.get("request"), named=True)

    @extend_schema_field(serializers.FloatField(allow_null=True))
    def get_cover_aspect_ratio(self, item: Item) -> float | None:
        photos = list(item.photos.all())
        return photos[0].aspect_ratio if photos else None

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_share_url(self, item: Item) -> str | None:
        return share_url(item, self.context.get("request"))

    def get_days_left(self, item: Item) -> int | None:
        # Worked out for all of the owner's items at once, and once per answer.
        context = cast(dict[str, Any], self.context)
        if "running_low" not in context:
            context["running_low"] = queries.running_low(item.owner)
        low: dict[Any, int] = context["running_low"]
        return low.get(item.pk)

    @extend_schema_field(serializers.UUIDField(allow_null=True))
    def get_live_session_id(self, item: Item) -> str | None:
        session = getattr(item, "live_session", None)
        return str(session.pk) if session else None

    def get_archived(self, item: Item) -> bool:
        return item.archived_at is not None


class ItemDetailSerializer(ItemSerializer):
    lots = LotSerializer(many=True)
    photos = PhotoSerializer(many=True)
    live_minutes = serializers.SerializerMethodField(
        help_text="Minutes measured in its live session, once that ended; else 0."
    )

    class Meta(ItemSerializer.Meta):
        fields = (
            *ItemSerializer.Meta.fields,
            "lots",
            "photos",
            "minutes_spent",
            "live_minutes",
        )

    def get_live_minutes(self, item: Item) -> int:
        session = getattr(item, "live_session", None)
        return round(session.active_minutes()) if session else 0


class LotQuantitySerializer(serializers.Serializer[Any]):
    lot = serializers.UUIDField(source="lot_id", allow_null=True)
    quantity = serializers.SerializerMethodField()

    def get_quantity(self, movement: StockMovement) -> int:
        return -movement.delta


class UsageSerializer(serializers.ModelSerializer[Usage]):
    creation = ItemRefSerializer()
    material = ItemRefSerializer()
    part_id = serializers.UUIDField(allow_null=True, help_text="Null for durable materials.")
    part_name = serializers.SerializerMethodField(
        help_text="Design used; empty for an item without designs, null for durable ones."
    )
    lots = serializers.SerializerMethodField(help_text="Which purchase the units came from.")
    reversed_at = serializers.SerializerMethodField(help_text="When it was taken back, if it was.")
    reversal_note = serializers.SerializerMethodField()

    class Meta:
        model = Usage
        fields = (
            "id",
            "creation",
            "material",
            "part_id",
            "part_name",
            "quantity",
            "lots",
            "note",
            "occurred_at",
            "recorded_at",
            "reversed_at",
            "reversal_note",
        )

    @extend_schema_field(serializers.CharField(allow_null=True))
    def get_part_name(self, usage: Usage) -> str | None:
        return usage.part.name if usage.part else None

    @extend_schema_field(LotQuantitySerializer(many=True))
    def get_lots(self, usage: Usage) -> list[dict[str, Any]]:
        used = [m for m in usage.movements.all() if m.reason == StockMovement.Reason.USED]
        return LotQuantitySerializer(used, many=True).data  # type: ignore[return-value]

    @extend_schema_field(serializers.DateTimeField(allow_null=True))
    def get_reversed_at(self, usage: Usage) -> str | None:
        reversal = getattr(usage, "reversal", None)
        return (
            serializers.DateTimeField().to_representation(reversal.occurred_at)
            if reversal
            else None
        )

    @extend_schema_field(serializers.CharField(allow_null=True))
    def get_reversal_note(self, usage: Usage) -> str | None:
        reversal = getattr(usage, "reversal", None)
        return reversal.note if reversal else None


class MonthOfUseSerializer(serializers.Serializer[Any]):
    month = serializers.DateField(help_text="Its first day.")
    times = serializers.IntegerField(help_text="Usages in creations, not counting undone.")


class UtcOffsetSerializer(serializers.Serializer[Any]):
    utc_offset = serializers.IntegerField(
        required=False,
        default=0,
        min_value=-14 * 60,
        max_value=14 * 60,
        help_text="Minutes ahead of UTC, for whose days these are.",
    )


class ItemEventSerializer(serializers.ModelSerializer[ItemEvent]):
    # From the context's `covers`: signed cover URL per item id, for a page at a time.
    thumbnail = serializers.SerializerMethodField(
        help_text="Signed URL of the cover, as it is now, of the creation or material the "
        "event mentions; null without one."
    )

    class Meta:
        model = ItemEvent
        fields = ("id", "type", "payload", "thumbnail", "occurred_at", "recorded_at")

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_thumbnail(self, event: ItemEvent) -> str | None:
        covers: dict[str, str | None] = self.context.get("covers", {})
        return covers.get(event.other_item_id or "")


class TagSerializer(serializers.Serializer[Any]):
    name = serializers.CharField()
    item_count = serializers.IntegerField()


class CopiedUsageSerializer(UsageSerializer):
    """Both items by their id alone: the phone has them."""

    creation = serializers.UUIDField(source="creation_id")  # type: ignore[assignment]
    material = serializers.UUIDField(source="material_id")  # type: ignore[assignment]


class CopiedEventSerializer(serializers.ModelSerializer[ItemEvent]):
    class Meta:
        model = ItemEvent
        fields = ("id", "item", "type", "payload", "occurred_at", "recorded_at")


class CopySerializer(serializers.Serializer[Any]):
    items = ItemDetailSerializer(
        many=True,
        help_text="As they are now, with their first 30 photos. `days_left` isn't worked out: "
        "it changes by the day.",
    )
    usages = CopiedUsageSerializer(many=True)
    events = CopiedEventSerializer(many=True, help_text="What happened, oldest first.")
    next = serializers.CharField(
        help_text="Where the next part begins: for `after`, right away if there's `more`, "
        "else whenever it's time to hear what changed since."
    )
    more = serializers.BooleanField(help_text="There's more to get right now.")


# ----------------------------------------------------------------------------- input ----


class OptionalURLField(serializers.CharField):
    """URL or "". Validated here rather than with a validator: spectacular turns a URL
    validator plus allow_blank into oneOf(uri, "") in the schema, which generated clients
    wrap in an awkward type. This way it is a plain string."""

    def __init__(self, **kwargs: Any) -> None:
        super().__init__(allow_blank=True, **kwargs)

    def to_internal_value(self, data: Any) -> str:
        value = super().to_internal_value(data)
        if value:
            try:
                URLValidator()(value)
            except DjangoValidationError as error:
                raise serializers.ValidationError(error.messages) from error
        return value


# Far more than anyone needs, and not so much that a page gets stuck on it.
LONG_TEXT, MOST_TAGS, MOST_AT_ONCE = 10_000, 60, 500
MOST_UNITS, MOST_PER_UNIT, LAST_PLACE = 1_000_000, 1_000, 32_767


class _ClientTimed(serializers.Serializer[Any]):
    occurred_at = serializers.DateTimeField(
        required=False, help_text="When it happened (device clock). Defaults to now."
    )

    def validate_occurred_at(self, value: dt.datetime) -> dt.datetime:
        """No later than now, whatever the clock of the phone says."""
        return min(value, timezone.now())


class _ToldLater(_ClientTimed):
    late = serializers.BooleanField(
        required=False,
        help_text="Done without a connection, and told only now: it counts, also when there's "
        "no longer enough in stock or it was changed again since.",
    )


class ItemPartInputSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(required=False, help_text="Client-generated (optional).")
    name = serializers.CharField(max_length=120)
    per_unit = serializers.IntegerField(min_value=1, max_value=MOST_PER_UNIT, default=1)


def _slug_or_empty(value: str) -> None:
    if value and not slug_re.match(value):
        raise serializers.ValidationError(_("Letters, numbers, hyphens and underscores only."))


class PackField(serializers.CharField):
    """The name of a washi pack. The apps know which ones there are, a newer one more."""

    def __init__(self, **kwargs: Any) -> None:
        validators = [_slug_or_empty]
        super().__init__(allow_blank=True, max_length=32, validators=validators, **kwargs)


class _ItemFields(_ToldLater):
    description = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)
    unit = serializers.CharField(required=False, allow_blank=True, max_length=30)
    visibility = serializers.ChoiceField(Item.Visibility.choices, required=False)
    shared_acquisition_fields = serializers.ListField(
        child=serializers.ChoiceField(Item.AcquisitionField.choices), required=False
    )
    tags = serializers.ListField(
        child=serializers.CharField(max_length=50),
        required=False,
        max_length=MOST_TAGS,
        help_text="Hashtags.",
    )
    sensitive = serializers.BooleanField(
        required=False, help_text="Adult or otherwise sensitive: blurred in the feed."
    )
    minutes_spent = serializers.IntegerField(
        required=False,
        min_value=0,
        max_value=60_000,
        help_text="Creations only: how long it took; 0 to leave it open.",
    )
    pack = PackField(
        required=False,
        help_text="Creations only: the washi pack it wears, e.g. `sakura`; empty for the "
        "everyday one.",
    )


class MaterialInputSerializer(serializers.Serializer[Any]):
    """A material or tool used in a new creation."""

    id = serializers.UUIDField(required=False, help_text="Client-generated usage id (optional).")
    material = serializers.UUIDField()
    part = serializers.UUIDField(
        required=False, allow_null=True, help_text="Required when the material has several."
    )
    quantity = serializers.IntegerField(
        min_value=1,
        max_value=MOST_UNITS,
        required=False,
        allow_null=True,
        help_text="Omit for tools.",
    )
    note = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)


class DrawerSerializer(serializers.Serializer[Any]):
    """Which of my materials and tools everyone may see, in my drawer."""

    add = serializers.ListField(
        child=serializers.UUIDField(), required=False, max_length=1000, help_text="Now public."
    )
    remove = serializers.ListField(
        child=serializers.UUIDField(), required=False, max_length=1000, help_text="Now private."
    )
    favorites = serializers.ListField(
        child=serializers.UUIDField(),
        required=False,
        max_length=4,
        help_text="Shown first, in this order. Leave out to keep them as they are.",
    )


class ItemCountSerializer(serializers.Serializer[Any]):
    count = serializers.IntegerField()


class _LotFields(_ClientTimed):
    acquired_on = serializers.DateField(required=False, allow_null=True)
    unit_price = serializers.DecimalField(
        max_digits=12, decimal_places=2, min_value=0, required=False, allow_null=True
    )
    currency = serializers.CharField(max_length=3, required=False, allow_blank=True)
    place = serializers.CharField(max_length=200, required=False, allow_blank=True)
    place_url = OptionalURLField(required=False, max_length=200)
    reason = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)
    notes = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)

    def validate_currency(self, value: str) -> str:
        return value.upper()


class LotCreateSerializer(_LotFields):
    id = serializers.UUIDField(required=False)
    units = serializers.IntegerField(
        min_value=1, max_value=MOST_UNITS, default=1, help_text="How many were bought."
    )


class ItemCreateSerializer(_ItemFields):
    id = serializers.UUIDField(required=False, help_text="Client-generated UUIDv7 (optional).")
    part_id = serializers.UUIDField(
        required=False,
        help_text="Client-generated id of its one part, without `parts` (optional).",
    )
    module = serializers.ChoiceField(
        Module.choices, default=DEFAULT_MODULE, help_text="The hobby it belongs to."
    )
    kind = serializers.ChoiceField(Item.Kind.choices)
    name = serializers.CharField(max_length=200)
    status = serializers.ChoiceField(
        Item.Status.choices,  # the shared StatusEnum; only active/wanted are accepted
        required=False,
        help_text="`active` (default) or `wanted`: on the wishlist until a purchase is recorded.",
    )
    parts = ItemPartInputSerializer(  # type: ignore[call-arg]
        many=True,
        required=False,
        max_length=MOST_AT_ONCE,
        help_text="What one unit contains (consumables only); omit for a single part.",
    )
    materials = MaterialInputSerializer(  # type: ignore[call-arg]
        many=True,
        required=False,
        max_length=MOST_AT_ONCE,
        help_text="Creations only: what it was made with. All are used, or none (one transaction).",
    )
    purchase = LotCreateSerializer(
        required=False, help_text="How it was bought, when that's known at once."
    )

    def validate_status(self, value: str) -> str:
        if value not in (Item.Status.ACTIVE, Item.Status.WANTED):
            raise serializers.ValidationError(_("New items are either owned (active) or wanted."))
        return value


class ItemUpdateSerializer(_ItemFields):
    name = serializers.CharField(max_length=200, required=False)
    status = serializers.ChoiceField(Item.Status.choices, required=False)
    archived = serializers.BooleanField(required=False)
    buy_again = serializers.BooleanField(
        required=False,
        help_text="Put something owned on the wishlist too; recording a purchase takes it off.",
    )


class LotUpdateSerializer(_LotFields, _ToldLater):
    """Units can't change after purchase: correct stock with an adjustment instead."""


class UsageCreateSerializer(_ToldLater):
    id = serializers.UUIDField(required=False)
    creation = serializers.UUIDField()
    material = serializers.UUIDField()
    part = serializers.UUIDField(
        required=False, allow_null=True, help_text="Required when the material has several."
    )
    quantity = serializers.IntegerField(
        min_value=1,
        max_value=MOST_UNITS,
        required=False,
        allow_null=True,
        help_text="Omit for durable materials.",
    )
    note = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)


class UsageReverseSerializer(_ToldLater):
    note = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)


class AdjustmentSerializer(_ToldLater):
    id = serializers.UUIDField(
        required=False, help_text="Client-generated id of its place in the history (optional)."
    )
    part = serializers.UUIDField(required=False, help_text="Defaults to the only part.")
    delta = serializers.IntegerField(
        min_value=-ItemPart.MOST,
        max_value=MOST_UNITS,
        help_text="Units to add (+) or remove (-).",
    )
    reason = serializers.ChoiceField(
        [StockMovement.Reason.ADJUSTED, StockMovement.Reason.LOST],
        default=StockMovement.Reason.ADJUSTED,
    )
    note = serializers.CharField(required=False, allow_blank=True, max_length=LONG_TEXT)


class PhotoCreateSerializer(_ClientTimed):
    id = serializers.UUIDField(required=False, help_text="Client-generated (optional).")
    photo = serializers.CharField(
        help_text="Of an upload that's done: what `uploads/` called `photo`."
    )
    caption = serializers.CharField(max_length=300, required=False, allow_blank=True)


class PartCreateSerializer(_ClientTimed):
    id = serializers.UUIDField(
        required=False,
        help_text="Client-generated (optional). The one part of an item that wasn't broken down "
        "yet becomes the first design, and keeps the id it has.",
    )
    name = serializers.CharField(max_length=120)
    per_unit = serializers.IntegerField(
        min_value=1, max_value=MOST_PER_UNIT, default=1, help_text="How many per unit."
    )


class PartUpdateSerializer(_ClientTimed):
    name = serializers.CharField(max_length=120)


class PhotoUpdateSerializer(_ClientTimed):
    caption = serializers.CharField(max_length=300, required=False, allow_blank=True)
    position = serializers.IntegerField(min_value=0, max_value=LAST_PLACE, required=False)
