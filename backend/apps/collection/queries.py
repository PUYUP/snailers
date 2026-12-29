"""Questions about items that need more than one row to answer."""

import datetime as dt
import uuid
from collections.abc import Sequence
from typing import Any

from django.db.models import (
    Count,
    F,
    IntegerField,
    Min,
    OuterRef,
    Prefetch,
    QuerySet,
    Subquery,
    Sum,
    Window,
)
from django.db.models.functions import Coalesce, RowNumber, TruncMonth
from django.utils import timezone

from apps.collection.models import Item, ItemPart, ItemPhoto, Usage
from apps.users.models import User

FEWEST_MONTHS, MOST_MONTHS = 6, 24
# How fast something is used goes by the last three months; one busy week isn't a habit,
# so what was used counts as spread over a month at the least.
PACE_DAYS, FEWEST_DAYS = 90, 30
SOON_DAYS = 45


def first_of_each(rows: QuerySet[Any], of: str, order: Sequence[str], most: int) -> QuerySet[Any]:
    """The first few of `rows` for each `of`. To prefetch: there a slice isn't allowed."""
    place = Window(RowNumber(), partition_by=F(of), order_by=order)
    return rows.annotate(place_of_each=place).filter(place_of_each__lte=most).order_by(*order)


def first_photos(of: str = "photos", most: int = 1) -> Prefetch[Any, Any, Any]:
    """To prefetch only the cover, or the first few: what was made live has hundreds."""
    order = ("position", "created_at")
    return Prefetch(of, first_of_each(ItemPhoto.objects.all(), "item", order, most))


def how_many(rows: QuerySet[Any], of: str) -> Coalesce:
    """How many of `rows` belong to each row of the query this goes in (`of` is their field for
    it, compared to its key). Each count by itself: joined together in one query, they would
    multiply each other."""
    mine = rows.filter(**{of: OuterRef("pk")}).order_by().values(of)
    counted = mine.annotate(how_many=Count("pk")).values("how_many")
    return Coalesce(Subquery(counted, output_field=IntegerField()), 0)


def times_used() -> Coalesce:
    """In how many places an item is in use; the undone don't count."""
    return how_many(Usage.objects.standing(), "material")


def _back(month: dt.date, by: int) -> dt.date:
    year, index = divmod(month.year * 12 + month.month - 1 - by, 12)
    return dt.date(year, index + 1, 1)


def use_by_month(item: Item, zone: dt.timezone) -> list[dict[str, Any]]:
    """How many times it was used in a creation, each month from its first use to now (at
    least 6 months, at most the last 24); nothing if it never was."""
    times = {
        at.date(): count
        for at, count in item.used_in.standing()
        .order_by()
        .annotate(month=TruncMonth("occurred_at", tzinfo=zone))
        .values_list("month")
        .annotate(Count("id"))
    }
    if not times:
        return []
    now = max(timezone.now().astimezone(zone).date().replace(day=1), max(times))
    first = min(times)
    length = (now.year - first.year) * 12 + now.month - first.month + 1
    months = range(min(max(length, FEWEST_MONTHS), MOST_MONTHS) - 1, -1, -1)
    return [{"month": _back(now, i), "times": times.get(_back(now, i), 0)} for i in months]


def running_low(owner: User) -> dict[uuid.UUID, int]:
    """My materials that run out soon at the pace I use them, with in about how many days.
    Used only once lately says nothing yet."""
    now = timezone.now()
    used = {
        row["material"]: row
        for row in Usage.objects.standing()
        .filter(
            material__owner=owner,
            material__kind=Item.Kind.CONSUMABLE,
            material__status=Item.Status.ACTIVE,
            material__archived_at__isnull=True,
            occurred_at__gte=now - dt.timedelta(days=PACE_DAYS),
        )
        .order_by()
        .values("material")
        .annotate(units=Sum("quantity"), times=Count("id"), since=Min("occurred_at"))
        if row["times"] > 1 and row["units"]
    }
    stock = (
        ItemPart.objects.filter(item__in=used)
        .order_by()
        .values_list("item")
        .annotate(left=Sum("quantity"))
    )
    low = {}
    for item, left in stock:
        days = max(FEWEST_DAYS, (now - used[item]["since"]).days)
        lasts = round(left * days / used[item]["units"])
        if left > 0 and lasts <= SOON_DAYS:
            low[item] = max(1, lasts)
    return low
