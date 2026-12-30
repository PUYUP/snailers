import datetime as dt
from typing import Any

from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.api.v1.serializers import ItemRefSerializer, UtcOffsetSerializer
from apps.collection.models import Item
from apps.core.media import signed_url
from apps.live.api.v1.serializers import note_of
from apps.stats import book


class StatsQuerySerializer(UtcOffsetSerializer):
    start = serializers.DateField(required=False, help_text="First day. Default: the beginning.")
    end = serializers.DateField(required=False, help_text="Last day, included. Default: today.")

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        start, end = attrs.get("start"), attrs.get("end")
        for field, day in (("start", start), ("end", end)):
            if day and not 1970 <= day.year <= 2200:
                raise serializers.ValidationError({field: [_("Pick a day between 1970 and 2200.")]})
        if start and end and start > end:
            raise serializers.ValidationError({"end": [_("The last day is before the first.")]})
        return attrs


class FavouriteSerializer(serializers.Serializer[Any]):
    item = ItemRefSerializer()
    creations = serializers.IntegerField(help_text="How many creations it was used in.")
    quantity = serializers.IntegerField(allow_null=True, help_text="Pieces used; null for tools.")


class MoneySerializer(serializers.Serializer[Any]):
    currency = serializers.CharField(allow_blank=True)
    total = serializers.DecimalField(max_digits=20, decimal_places=2)


class ShopSerializer(serializers.Serializer[Any]):
    place = serializers.CharField(allow_blank=True, help_text="Empty: no shop written down.")
    total = serializers.DecimalField(max_digits=20, decimal_places=2)


class CreationCostSerializer(serializers.Serializer[Any]):
    item = ItemRefSerializer()
    cost = serializers.DecimalField(max_digits=20, decimal_places=2)


class TagCountSerializer(serializers.Serializer[Any]):
    name = serializers.CharField()
    count = serializers.IntegerField()


class ActiveDaySerializer(serializers.Serializer[Any]):
    date = serializers.DateField()
    count = serializers.IntegerField(help_text="Things done that day.")


class BucketSerializer(serializers.Serializer[Any]):
    start = serializers.DateField()
    minutes = serializers.IntegerField()
    spent = serializers.DecimalField(max_digits=20, decimal_places=2)
    creations = serializers.IntegerField()


class StatsSerializer(serializers.Serializer[Any]):
    """`…_before`: the same, in the period as long right before; null for all time."""

    start = serializers.DateField()
    end = serializers.DateField()
    minutes = serializers.IntegerField(
        help_text="Spent making: as written on a creation, or else measured in its live "
        "session, where a pause counts for at most 30 minutes. With the pages of digital "
        "journals, where one counts for at most a minute."
    )
    minutes_before = serializers.IntegerField(allow_null=True)
    timed = serializers.IntegerField(help_text="How many creations those minutes are from.")
    longest = serializers.IntegerField(help_text="Minutes in the one that took the longest.")
    currency = serializers.CharField(allow_blank=True, help_text="The one mostly paid in.")
    spent = serializers.DecimalField(
        max_digits=20, decimal_places=2, help_text="In `currency`, on materials and tools."
    )
    spent_before = serializers.DecimalField(max_digits=20, decimal_places=2, allow_null=True)
    spent_other = MoneySerializer(many=True, help_text="In other currencies.")
    purchases = serializers.IntegerField(help_text="With a price written down.")
    shops = ShopSerializer(
        many=True, help_text="In `currency`, the most first. Empty without snailog PRO."
    )
    creation_costs = CreationCostSerializer(
        many=True,
        help_text="Worth of the materials in what was finished, in `currency`, the most first. "
        "Empty without snailog PRO.",
    )
    cost_per_creation = serializers.DecimalField(
        max_digits=20,
        decimal_places=2,
        allow_null=True,
        help_text="Average worth of the materials in a creation.",
    )
    creations = serializers.IntegerField()
    creations_before = serializers.IntegerField(allow_null=True)
    likes = serializers.IntegerField(help_text="From others.")
    materials = FavouriteSerializer(many=True)
    tools = FavouriteSerializer(many=True)
    tags = TagCountSerializer(many=True)
    active_days = serializers.IntegerField()
    best_streak = serializers.IntegerField(help_text="Weeks in a row with something done.")
    days = ActiveDaySerializer(many=True)
    weekdays = serializers.ListField(
        child=serializers.IntegerField(), help_text="Active days per weekday, from Monday."
    )
    hours = serializers.ListField(
        child=serializers.IntegerField(), help_text="Active hours per hour of the day, from 0."
    )
    bucket = serializers.ChoiceField(choices=["day", "week", "month", "year"])
    buckets = BucketSerializer(many=True, help_text="From start to end, none left out.")
    waiting_count = serializers.IntegerField(
        help_text="Materials at hand that were never used, whatever the period."
    )
    waiting = ItemRefSerializer(many=True, help_text="A few of them, waiting the longest.")


class StatsSummarySerializer(serializers.Serializer[Any]):
    """Of all time, for the home page."""

    minutes = serializers.IntegerField()
    spent = serializers.DecimalField(max_digits=20, decimal_places=2)
    currency = serializers.CharField(allow_blank=True)
    creations = serializers.IntegerField()
    favourites = ItemRefSerializer(many=True, help_text="The materials used the most.")


class BookQuerySerializer(StatsQuerySerializer):
    start = serializers.DateField(help_text="First day.")
    end = serializers.DateField(help_text="Last day, included; at most a year later.")
    limit = serializers.IntegerField(
        required=False,
        min_value=1,
        max_value=100,
        help_text="Only so many of them, from `offset` on; without it all there are.",
    )
    offset = serializers.IntegerField(default=0, min_value=0, max_value=1_000_000)

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        attrs = super().validate(attrs)
        if attrs["end"] - attrs["start"] > dt.timedelta(days=366):
            raise serializers.ValidationError({"end": [_("A book holds a year at most.")]})
        return attrs


class BookPhotoSerializer(serializers.Serializer[Any]):
    image = serializers.URLField(help_text="Signed.")
    thumbnail = serializers.URLField()
    aspect_ratio = serializers.FloatField(help_text="Width / height.")
    caption = serializers.CharField(allow_blank=True)
    live = serializers.BooleanField(help_text="Taken while live: among the moments too.")


class BookUseSerializer(serializers.Serializer[Any]):
    item = ItemRefSerializer()
    quantity = serializers.IntegerField(allow_null=True, help_text="Pieces; null for tools.")


class BookMomentSerializer(serializers.Serializer[Any]):
    at = serializers.DateTimeField()
    note = serializers.CharField(allow_blank=True)
    image = serializers.URLField(allow_null=True, help_text="Signed; null for only words.")
    thumbnail = serializers.URLField(allow_null=True)


class BookCreationSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    name = serializers.CharField()
    description = serializers.CharField(allow_blank=True)
    pack = serializers.CharField(
        allow_blank=True, help_text="The washi pack it wears; empty for the everyday one."
    )
    private = serializers.SerializerMethodField()
    published_at = serializers.DateTimeField()
    minutes = serializers.SerializerMethodField(help_text="Spent making it; 0 when not known.")
    photos = serializers.SerializerMethodField(help_text="Cover first.")
    made_with = serializers.SerializerMethodField(help_text="Materials first, then tools.")
    made_live = serializers.SerializerMethodField()
    moments = serializers.SerializerMethodField(
        help_text="Photos and notes of its live session, oldest first."
    )

    def get_private(self, creation: Item) -> bool:
        return creation.visibility == Item.Visibility.PRIVATE

    def get_minutes(self, creation: Item) -> int:
        return book.minutes_of(creation)

    def get_made_live(self, creation: Item) -> bool:
        return book.session_of(creation) is not None

    @extend_schema_field(BookPhotoSerializer(many=True))
    def get_photos(self, creation: Item) -> list[dict[str, Any]]:
        request = self.context.get("request")
        session = book.session_of(creation)
        taken = {update.image.name for update in session.updates.all()} if session else set()
        return [
            {
                "image": signed_url(photo.image, request),
                "thumbnail": signed_url(photo.thumbnail or photo.image, request),
                "aspect_ratio": photo.aspect_ratio,
                "caption": photo.caption,
                "live": photo.image.name in taken,
            }
            for photo in creation.photos.all()
        ]

    @extend_schema_field(BookUseSerializer(many=True))
    def get_made_with(self, creation: Item) -> Any:
        return BookUseSerializer(book.made_with(creation), many=True, context=self.context).data

    @extend_schema_field(BookMomentSerializer(many=True))
    def get_moments(self, creation: Item) -> list[dict[str, Any]]:
        session = book.session_of(creation)
        if session is None:
            return []
        request = self.context.get("request")
        captions = {photo.image.name: photo.caption for photo in creation.photos.all()}
        return [
            {
                "at": update.created_at,
                "note": note_of(update, captions),
                "image": signed_url(update.image, request),
                "thumbnail": signed_url(update.thumbnail or update.image, request),
            }
            for update in session.updates.all()
            if update.note or update.image
        ]
