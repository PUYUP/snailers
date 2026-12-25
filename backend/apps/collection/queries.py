"""Questions about items that need more than one row to answer."""

import datetime as dt
from typing import Any

from django.db.models import Count
from django.db.models.functions import TruncMonth
from django.utils import timezone

from apps.collection.models import Item

FEWEST_MONTHS, MOST_MONTHS = 6, 24


def _back(month: dt.date, by: int) -> dt.date:
    year, index = divmod(month.year * 12 + month.month - 1 - by, 12)
    return dt.date(year, index + 1, 1)


def use_by_month(item: Item, zone: dt.timezone) -> list[dict[str, Any]]:
    """How many times it was used in a creation, each month from its first use to now (at
    least 6 months, at most the last 24); nothing if it never was."""
    times = {
        at.date(): count
        for at, count in item.used_in.filter(reversal__isnull=True)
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
