"""
The collection as a phone keeps it, to show and to count with while there's no connection.

The app asks for one part after another, each at the `next` of the one before. First comes
everything there is: the items, then what was used where, then what happened. After that it
gets what changed whenever it asks again: the events since, and the items and usages they are
about, whole and as they are now. The app puts them in the place of what it has.

What is given twice does no harm, what is left out does. So each time it begins a little before
where it had come: a change that was still being written then may only be visible now.
"""

import datetime as dt
import uuid
from collections.abc import Sequence
from dataclasses import dataclass, field

from django.db.models import Q, QuerySet
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from apps.collection import queries
from apps.collection.models import Item, ItemEvent, Usage
from apps.users.models import User

# How many at once, when it's everything and when it's what changed.
ITEMS, USAGES, EVENTS, CHANGES = 100, 500, 1000, 200
# A creation made live can have hundreds; the phone keeps the first ones.
PHOTOS = 30
OVERLAP = dt.timedelta(minutes=2)
_FIRST = uuid.UUID(int=0)
_EPOCH = dt.datetime(1970, 1, 1, tzinfo=dt.UTC)


@dataclass(frozen=True)
class Copy:
    next: str
    more: bool = True
    items: Sequence[Item] = field(default_factory=list)
    usages: Sequence[Usage] = field(default_factory=list)
    events: Sequence[ItemEvent] = field(default_factory=list)


def part(owner: User, after: str) -> Copy:
    now = timezone.now()
    try:
        match after.split("."):
            case [""]:
                return _items(owner, _FIRST, now - OVERLAP)
            case ["items", pk, start]:
                return _items(owner, uuid.UUID(pk), _moment(start))
            case ["usages", pk, start]:
                return _usages(owner, uuid.UUID(pk), _moment(start))
            case ["events", at, pk, start]:
                return _events(owner, _moment(at), uuid.UUID(pk), _moment(start))
            case ["since", at, pk]:
                return _changes(owner, _moment(at), uuid.UUID(pk), now)
    except ValueError, OverflowError:
        pass
    raise ValidationError({"after": ["What `next` said."]})


def _place(kind: str, *where: uuid.UUID | dt.datetime) -> str:
    """Where the next part begins, as the app gives it back."""
    return ".".join(
        [
            kind,
            *(
                str((it - _EPOCH) // dt.timedelta(microseconds=1))
                if isinstance(it, dt.datetime)
                else it.hex
                for it in where
            ),
        ]
    )


def _moment(number: str) -> dt.datetime:
    return _EPOCH + dt.timedelta(microseconds=int(number))


# ------------------------------------------------------------------ everything there is ----


def _items_of(owner: User) -> QuerySet[Item]:
    """Those of the digital journal have their own place."""
    # django-stubs doesn't know taggit's manager; taggit supports prefetching it.
    items = Item.objects.filter(owner=owner).exclude(kind=Item.Kind.PAGE)
    return (
        items.select_related("live_session")
        .prefetch_related("tags", "parts", "lots", queries.first_photos(most=PHOTOS))  # type: ignore[misc]
        .annotate(times_used=queries.times_used())
    )


def _usages_of(owner: User) -> QuerySet[Usage]:
    usages = Usage.objects.filter(actor=owner).select_related("part", "reversal")
    return usages.prefetch_related("movements")


def _events_after(owner: User, at: dt.datetime, pk: uuid.UUID) -> QuerySet[ItemEvent]:
    later = Q(recorded_at__gt=at) | Q(recorded_at=at, pk__gt=pk)
    mine = ItemEvent.objects.filter(later, recorded_at__gte=at, actor=owner, item__owner=owner)
    return mine.order_by("recorded_at", "pk")


def _items(owner: User, after: uuid.UUID, start: dt.datetime) -> Copy:
    rows = list(_items_of(owner).filter(pk__gt=after).order_by("pk")[:ITEMS])
    if len(rows) == ITEMS:
        return Copy(items=rows, next=_place("items", rows[-1].pk, start))
    return Copy(items=rows, next=_place("usages", _FIRST, start))


def _usages(owner: User, after: uuid.UUID, start: dt.datetime) -> Copy:
    rows = list(_usages_of(owner).filter(pk__gt=after).order_by("pk")[:USAGES])
    if len(rows) == USAGES:
        return Copy(usages=rows, next=_place("usages", rows[-1].pk, start))
    return Copy(usages=rows, next=_place("events", _EPOCH, _FIRST, start))


def _events(owner: User, at: dt.datetime, pk: uuid.UUID, start: dt.datetime) -> Copy:
    """Up to when the copy was begun; what came after that is a change."""
    rows = list(_events_after(owner, at, pk).filter(recorded_at__lte=start)[:EVENTS])
    if len(rows) == EVENTS:
        return Copy(events=rows, next=_place("events", rows[-1].recorded_at, rows[-1].pk, start))
    return Copy(events=rows, next=_place("since", start, _FIRST))


# ------------------------------------------------------------------------- what changed ----


def _changes(owner: User, at: dt.datetime, pk: uuid.UUID, now: dt.datetime) -> Copy:
    events = list(_events_after(owner, at, pk)[:CHANGES])
    more = len(events) == CHANGES
    items = {event.item_id for event in events}
    # Nothing is written down on the creation when its live session ends without it being
    # finished, but the time it took is known then.
    ended = Item.objects.filter(owner=owner, live_session__ended_at__gt=at)
    items |= set(ended.values_list("pk", flat=True))
    usages = {event.payload["usage"] for event in events if "usage" in event.payload}
    return Copy(
        items=list(_items_of(owner).filter(pk__in=items)) if items else [],
        usages=list(_usages_of(owner).filter(pk__in=usages)) if usages else [],
        events=events,
        next=_place("since", events[-1].recorded_at, events[-1].pk)
        if more
        else _place("since", now - OVERLAP, _FIRST),
        more=more,
    )
