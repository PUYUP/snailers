from typing import Any

from rest_framework import serializers

from apps.collection.api.v1.serializers import ItemRefSerializer, UtcOffsetSerializer


class StatsQuerySerializer(UtcOffsetSerializer):
    start = serializers.DateField(required=False, help_text="First day. Default: the beginning.")
    end = serializers.DateField(required=False, help_text="Last day, included. Default: today.")

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        start, end = attrs.get("start"), attrs.get("end")
        for field, day in (("start", start), ("end", end)):
            if day and not 1970 <= day.year <= 2200:
                raise serializers.ValidationError({field: ["Pick a day between 1970 and 2200."]})
        if start and end and start > end:
            raise serializers.ValidationError({"end": ["The last day is before the first."]})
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
        "session, where a pause counts for at most 30 minutes."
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
