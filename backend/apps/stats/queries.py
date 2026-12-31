"""What a hobby adds up to: time, money, creations and favourites, over any period.

Days are the person's own (their UTC offset). Usages taken back don't count.
"""

import datetime as dt
from collections import Counter, defaultdict
from collections.abc import Iterable
from dataclasses import dataclass
from decimal import Decimal
from functools import cached_property
from typing import Any

from django.db.models import Count, DecimalField, ExpressionWrapper, F, Min, Q, QuerySet, Sum
from django.utils import timezone

from apps.collection.models import Item, Lot, StockMovement, Usage
from apps.collection.queries import first_photos
from apps.feed.models import Like
from apps.journal.models import Recording
from apps.live.models import LiveSession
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

    def on(self, field: str, *, as_milliseconds: bool = False) -> Q:
        """Rows whose timestamp `field` falls in it (some are kept in milliseconds)."""

        def at(day: dt.date) -> Any:
            midnight = self._midnight(day)
            return round(midnight.timestamp() * 1000) if as_milliseconds else midnight

        when = Q()
        if self.start:
            when &= Q(**{f"{field}__gte": at(self.start)})
        if self.end:
            when &= Q(**{f"{field}__lt": at(self.end + dt.timedelta(days=1))})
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
        return Usage.objects.standing().filter(period.on("occurred_at"), creation__in=self.items)

    def creations(self, period: Period) -> QuerySet[Item]:
        return self.items.filter(
            period.on("published_at"), kind=Item.Kind.CREATION, published_at__isnull=False
        )

    def timed(self, period: Period) -> list[tuple[dt.datetime, float]]:
        """When something was made, and the minutes it took: what they wrote down, or else
        what its live session measured."""
        sessions = LiveSession.objects.filter(
            period.on("started_at"), creation__in=self.items, ended_at__isnull=False
        ).select_related("creation")
        spent: list[tuple[dt.datetime, float]] = [
            (one.started_at, one.creation.minutes_spent or one.active_minutes())
            for one in sessions.only("started_at", "ended_at", "minutes", "creation__minutes_spent")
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
        pieces = Recording.objects.filter(
            period.on("began", as_milliseconds=True), owner=self.me, seconds__gt=0
        )
        pages = pieces.order_by().values("page").annotate(first=Min("began"), all=Sum("seconds"))
        return [
            (dt.datetime.fromtimestamp(page["first"] / 1000, tz=dt.UTC), page["all"] / 60)
            for page in pages
        ]

    @property
    def _priced(self) -> QuerySet[Lot]:
        return Lot.objects.filter(item__in=self.items, unit_price__isnull=False).order_by()

    @cached_property
    def _lots(self) -> list[Any]:
        """Asked once: of this period, of the one before it, and which currency it mostly is."""
        fields = ("acquired_on", "created_at", "currency", "unit_price", "units", "place")
        return list(self._priced.values_list(*fields))

    def purchases(self, period: Period) -> list[Purchase]:
        """Those with a price, on the day written down (else the day they were added)."""
        rows = []
        for acquired_on, created_at, currency, price, units, place in self._lots:
            day = acquired_on or period.day(created_at)
            if day in period:
                rows.append(Purchase(day, currency, price * units, place))
        return rows

    def currency(self) -> str:
        """The one they mostly pay in, whatever the period."""
        paid = Counter(lot[2] for lot in self._lots)
        return min(paid, key=lambda one: (-paid[one], one), default="")

    def spent(self) -> tuple[str, Decimal]:
        """That one, and all that went out in it, ever."""
        price = ExpressionWrapper(F("unit_price") * F("units"), DecimalField())
        paid = self._priced.values("currency").annotate(n=Count("id"), all=Sum(price))
        most = paid.order_by("-n", "currency").first()
        return (most["currency"], most["all"]) if most else ("", Decimal())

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
        found = Item.objects.prefetch_related(first_photos()).in_bulk(
            [row["material"] for row in rows]
        )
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
            )
            .order_by()
            .values_list("lot_id", "usage__creation_id", "delta")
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
        usages = Usage.objects.standing().filter(creation__in=self.creations(period))
        costs = self.costs(usages, currency)
        top = sorted(costs, key=lambda pk: (-costs[pk], str(pk)))[:DEAREST]
        found = Item.objects.prefetch_related(first_photos()).in_bulk(top)
        return [{"item": found[pk], "cost": costs[pk].quantize(CENT)} for pk in top if costs[pk]]

    def waiting(self) -> QuerySet[Item]:
        """Materials at hand that were never used, longest first."""
        used = Usage.objects.standing().filter(material__in=self.items)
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
    used = list(hobby.usages(period).order_by().values_list("occurred_at", flat=True).distinct())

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
        "waiting": list(waiting.prefetch_related(first_photos())[:TOP]),
    }


def summary(me: User, module: str | None) -> dict[str, Any]:
    """The few numbers for the home page, of all time."""
    hobby = Hobby(me, module)
    ever = Period(None, None, dt.UTC)
    currency, spent = hobby.spent()
    return {
        "minutes": round(sum(minutes for _, minutes in hobby.timed(ever))),
        "spent": spent,
        "currency": currency,
        "creations": hobby.creations(ever).count(),
        "favourites": [r["item"] for r in hobby.favourites(ever, Item.Kind.CONSUMABLE)[:3]],
    }
