"""What a hobby adds up to: time, money, creations and favourites, over any period.

Days are the person's own (their UTC offset). Usages taken back don't count.
"""

import datetime as dt
from collections import Counter, defaultdict
from collections.abc import Iterable
from dataclasses import dataclass
from decimal import Decimal
from typing import Any

from django.db.models import Count, Q, QuerySet, Sum
from django.utils import timezone

from apps.collection.models import Item, Lot, StockMovement, Usage
from apps.feed.models import Like
from apps.journal.models import Recording
from apps.live.models import LiveSession, LiveUpdate, active_minutes
from apps.modules.registry import Module
from apps.pro import plans
from apps.users.models import User

TOP = 5
DEAREST = 10
CENT = Decimal("0.01")


@dataclass(frozen=True)
class Period:
    """Whole days, both included; None is open."""

    start: dt.date | None
    end: dt.date | None
    zone: dt.timezone

    def day(self, at: dt.datetime) -> dt.date:
        return at.astimezone(self.zone).date()

    def __contains__(self, day: dt.date) -> bool:
        return (self.start is None or day >= self.start) and (self.end is None or day <= self.end)

    def on(self, field: str) -> Q:
        """Rows whose timestamp `field` falls in it."""
        when = Q()
        if self.start:
            when &= Q(**{f"{field}__gte": self._midnight(self.start)})
        if self.end:
            when &= Q(**{f"{field}__lt": self._midnight(self.end + dt.timedelta(days=1))})
        return when

    def _midnight(self, day: dt.date) -> dt.datetime:
        return dt.datetime.combine(day, dt.time(), self.zone)

    def before(self) -> Period | None:
        """The period as long right before it, to compare with."""
        if self.start is None or self.end is None:
            return None
        length = self.end - self.start + dt.timedelta(days=1)
        if (self.start - dt.date.min) < length:
            return None
        return Period(self.start - length, self.start - dt.timedelta(days=1), self.zone)


@dataclass(frozen=True)
class Purchase:
    day: dt.date
    currency: str
    total: Decimal
    place: str


class Hobby:
    """One person's things in one hobby (or in all)."""

    def __init__(self, me: User, module: str | None) -> None:
        self.me = me
        self.module = module
        self.items = Item.objects.filter(owner=me, **({"module": module} if module else {}))

    # ------------------------------------------------------------------- rows ----

    def usages(self, period: Period) -> QuerySet[Usage]:
        return Usage.objects.filter(
            period.on("occurred_at"), creation__in=self.items, reversal__isnull=True
        )

    def creations(self, period: Period) -> QuerySet[Item]:
        return self.items.filter(
            period.on("published_at"), kind=Item.Kind.CREATION, published_at__isnull=False
        )

    def timed(self, period: Period) -> list[tuple[dt.datetime, float]]:
        """When something was made, and the minutes it took: what they wrote down, or else
        what its live session measured."""
        sessions = list(
            LiveSession.objects.filter(
                period.on("started_at"), creation__in=self.items, ended_at__isnull=False
            ).values_list("id", "creation_id", "started_at", "ended_at", "creation__minutes_spent")
        )
        moments: dict[Any, list[dt.datetime]] = defaultdict(list)
        for session, at in LiveUpdate.objects.filter(
            session__in=[row[0] for row in sessions]
        ).values_list("session_id", "created_at"):
            moments[session].append(at)
        for creation, at in Usage.objects.filter(
            creation__in=[row[1] for row in sessions]
        ).values_list("creation_id", "occurred_at"):
            moments[creation].append(at)
        spent: list[tuple[dt.datetime, float]] = [
            (
                start,
                written or active_minutes(start, end, moments[session] + moments[creation]),
            )
            for session, creation, start, end, written in sessions
            if end is not None
        ]
        written_down = self.creations(period).filter(minutes_spent__gt=0, live_session=None)
        spent += [
            (at, minutes)
            for at, minutes in written_down.values_list("published_at", "minutes_spent")
            if at is not None
        ]
        return [*spent, *self._on_pages(period)]

    def _on_pages(self, period: Period) -> list[tuple[dt.datetime, float]]:
        """The same, of each page of a digital journal: as its recordings measured."""
        if self.module not in (None, Module.JOURNALING):
            return []
        began: dict[str, dt.datetime] = {}
        seconds: dict[str, int] = defaultdict(int)
        pieces = Recording.objects.filter(owner=self.me, seconds__gt=0).order_by("began")
        for page, at, long in pieces.values_list("page", "began", "seconds"):
            moment = dt.datetime.fromtimestamp(at / 1000, tz=dt.UTC)
            if period.day(moment) in period:
                began.setdefault(page, moment)
                seconds[page] += long
        return [(began[page], seconds[page] / 60) for page in began]

    def purchases(self, period: Period) -> list[Purchase]:
        """Those with a price, on the day written down (else the day they were added)."""
        lots = Lot.objects.filter(item__in=self.items, unit_price__isnull=False)
        rows = []
        for lot in lots.only(
            "acquired_on", "created_at", "currency", "unit_price", "units", "place"
        ):
            day = lot.acquired_on or period.day(lot.created_at)
            if day in period:
                total = (lot.unit_price or Decimal()) * lot.units
                rows.append(Purchase(day, lot.currency, total, lot.place))
        return rows

    def currency(self) -> str:
        """The one they mostly pay in, whatever the period."""
        most = (
            Lot.objects.filter(item__in=self.items, unit_price__isnull=False)
            .values("currency")
            .annotate(n=Count("id"))
            .order_by("-n", "currency")
            .first()
        )
        return most["currency"] if most else ""

    # ---------------------------------------------------------------- answers ----

    def favourites(self, period: Period, kind: str) -> list[dict[str, Any]]:
        """Used in the most creations."""
        rows = list(
            self.usages(period)
            .filter(material__kind=kind)
            .values("material")
            .annotate(creations=Count("creation", distinct=True), quantity=Sum("quantity"))
            .order_by("-creations", "-quantity", "material__name")[:TOP]
        )
        found = Item.objects.prefetch_related("photos").in_bulk([r["material"] for r in rows])
        return [
            {
                "item": found[row["material"]],
                "creations": row["creations"],
                "quantity": row["quantity"],
            }
            for row in rows
        ]

    def costs(self, usages: QuerySet[Usage], currency: str) -> dict[Any, Decimal]:
        """What the materials in each creation cost: each piece its share of the purchase it
        came from. Only creations with a priced material are in it."""
        taken = list(
            StockMovement.objects.filter(
                usage__in=usages,
                reason=StockMovement.Reason.USED,
                lot__unit_price__isnull=False,
                lot__currency=currency,
            ).values_list("lot_id", "usage__creation_id", "delta")
        )
        if not taken:
            return {}
        pieces = dict(
            StockMovement.objects.filter(
                lot__in={row[0] for row in taken}, reason=StockMovement.Reason.ACQUIRED
            )
            .order_by()
            .values_list("lot")
            .annotate(Sum("delta"))
        )
        lots = Lot.objects.in_bulk({row[0] for row in taken})
        costs: dict[Any, Decimal] = defaultdict(Decimal)
        for lot_id, creation, delta in taken:
            lot, all_of_it = lots[lot_id], pieces.get(lot_id)
            costs[creation] += (
                -delta * (lot.unit_price or Decimal()) * lot.units / all_of_it
                if all_of_it
                else Decimal()
            )
        return costs

    def cost_per_creation(self, period: Period, currency: str) -> Decimal | None:
        """On average, of the materials used in the period."""
        costs = self.costs(self.usages(period), currency)
        return (sum(costs.values(), Decimal()) / len(costs)).quantize(CENT) if costs else None

    def dearest(self, period: Period, currency: str) -> list[dict[str, Any]]:
        """The creations finished in the period that cost the most, whenever their materials
        were used."""
        usages = Usage.objects.filter(creation__in=self.creations(period), reversal__isnull=True)
        costs = self.costs(usages, currency)
        top = sorted(costs, key=lambda pk: (-costs[pk], str(pk)))[:DEAREST]
        found = Item.objects.prefetch_related("photos").in_bulk(top)
        return [{"item": found[pk], "cost": costs[pk].quantize(CENT)} for pk in top if costs[pk]]

    def waiting(self) -> QuerySet[Item]:
        """Materials at hand that were never used, longest first."""
        used = Usage.objects.filter(material__in=self.items, reversal__isnull=True)
        return (
            self.items.filter(
                kind=Item.Kind.CONSUMABLE, status=Item.Status.ACTIVE, archived_at__isnull=True
            )
            .exclude(pk__in=used.values("material"))
            .order_by("created_at")
        )


def _streak(weeks: Iterable[dt.date]) -> int:
    """The most weeks in a row (given their Mondays)."""
    best = run = 0
    last: dt.date | None = None
    for week in sorted(weeks):
        run = run + 1 if last and week - last == dt.timedelta(days=7) else 1
        best, last = max(best, run), week
    return best


def _monday(day: dt.date) -> dt.date:
    return day - dt.timedelta(days=day.weekday())


def _bucket(size: str, day: dt.date) -> dt.date:
    match size:
        case "week":
            return _monday(day)
        case "month":
            return day.replace(day=1)
        case "year":
            return day.replace(month=1, day=1)
        case _:
            return day


def _next(size: str, start: dt.date) -> dt.date:
    match size:
        case "week":
            return start + dt.timedelta(days=7)
        case "month":
            return (start + dt.timedelta(days=32)).replace(day=1)
        case "year":
            return start.replace(year=start.year + 1)
        case _:
            return start + dt.timedelta(days=1)


def _size(days: int) -> str:
    if days <= 31:
        return "day"
    if days <= 120:
        return "week"
    return "month" if days <= 3 * 366 else "year"


def stats(
    me: User, module: str | None, start: dt.date | None, end: dt.date | None, zone: dt.timezone
) -> dict[str, Any]:
    hobby = Hobby(me, module)
    period = Period(start, end, zone)
    before = period.before()
    everything = plans.has_everything(me)

    timed = hobby.timed(period)
    purchases = hobby.purchases(period)
    currency = hobby.currency()
    made = list(hobby.creations(period).values_list("published_at", flat=True))
    used = list(hobby.usages(period).values_list("occurred_at", flat=True).distinct())

    spent = [p for p in purchases if p.currency == currency]
    others: dict[str, Decimal] = defaultdict(Decimal)
    shops: dict[str, Decimal] = defaultdict(Decimal)
    for purchase in purchases:
        if purchase.currency != currency:
            others[purchase.currency] += purchase.total
        else:
            shops[purchase.place] += purchase.total

    # Anything done counts as being at it: a creation finished, a material used, going live.
    published = [at for at in made if at]
    moments = [at.astimezone(zone) for at in [*published, *used, *(at for at, _ in timed)]]
    days = Counter(at.date() for at in moments)
    hours = Counter(
        at.hour for at in {at.replace(minute=0, second=0, microsecond=0) for at in moments}
    )
    weekdays = Counter(day.weekday() for day in days)

    known = [*days, *(p.day for p in purchases)]
    today = timezone.now().astimezone(zone).date()
    first = start or min(known, default=today)
    last = end or max([today, *known])
    if (last - first).days > 3 * 366:  # no decades of nothing before it all began
        first = max(first, min([last, *known]))
    size = _size((last - first).days + 1)
    minutes_in: dict[dt.date, float] = defaultdict(float)
    spent_in: dict[dt.date, Decimal] = defaultdict(Decimal)
    for at, minutes in timed:
        minutes_in[_bucket(size, period.day(at))] += minutes
    for purchase in spent:
        spent_in[_bucket(size, purchase.day)] += purchase.total
    made_in = Counter(_bucket(size, period.day(at)) for at in published)
    buckets = []
    at_bucket = _bucket(size, first)
    while at_bucket <= last:
        buckets.append(
            {
                "start": at_bucket,
                "minutes": round(minutes_in[at_bucket]),
                "spent": spent_in[at_bucket],
                "creations": made_in[at_bucket],
            }
        )
        at_bucket = _next(size, at_bucket)

    waiting = hobby.waiting()
    return {
        "start": first,
        "end": last,
        "minutes": round(sum(minutes for _, minutes in timed)),
        "minutes_before": before and round(sum(m for _, m in hobby.timed(before))),
        "timed": len(timed),
        "longest": round(max((minutes for _, minutes in timed), default=0)),
        "currency": currency,
        "spent": sum((p.total for p in spent), Decimal()),
        "spent_before": before
        and sum((p.total for p in hobby.purchases(before) if p.currency == currency), Decimal()),
        "spent_other": [{"currency": c, "total": t} for c, t in sorted(others.items())],
        "purchases": len(purchases),
        "shops": [
            {"place": place, "total": total}
            for place, total in sorted(shops.items(), key=lambda shop: (-shop[1], shop[0]))
        ]
        if everything
        else [],
        "creation_costs": hobby.dearest(period, currency) if everything else [],
        "cost_per_creation": hobby.cost_per_creation(period, currency),
        "creations": len(made),
        "creations_before": before and hobby.creations(before).count(),
        "likes": Like.objects.filter(period.on("created_at"), item__in=hobby.items)
        .exclude(user=me)
        .count(),
        "materials": hobby.favourites(period, Item.Kind.CONSUMABLE),
        "tools": hobby.favourites(period, Item.Kind.DURABLE),
        "tags": [
            {"name": name, "count": count}
            for name, count in hobby.creations(period)
            .filter(tags__name__isnull=False)
            .order_by()
            .values_list("tags__name")
            .annotate(count=Count("id", distinct=True))
            .order_by("-count", "tags__name")[:8]
        ],
        "active_days": len(days),
        "best_streak": _streak({_monday(day) for day in days}),
        "days": [{"date": day, "count": count} for day, count in sorted(days.items())],
        "weekdays": [weekdays[day] for day in range(7)],
        "hours": [hours[hour] for hour in range(24)],
        "bucket": size,
        "buckets": buckets,
        "waiting_count": waiting.count(),
        "waiting": list(waiting.prefetch_related("photos")[:TOP]),
    }


def summary(me: User, module: str | None) -> dict[str, Any]:
    """The few numbers for the home page, of all time."""
    hobby = Hobby(me, module)
    ever = Period(None, None, dt.UTC)
    currency = hobby.currency()
    return {
        "minutes": round(sum(minutes for _, minutes in hobby.timed(ever))),
        "spent": sum((p.total for p in hobby.purchases(ever) if p.currency == currency), Decimal()),
        "currency": currency,
        "creations": hobby.creations(ever).count(),
        "favourites": [r["item"] for r in hobby.favourites(ever, Item.Kind.CONSUMABLE)[:3]],
    }
