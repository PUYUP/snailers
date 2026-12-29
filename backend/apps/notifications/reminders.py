"""
A word of our own now and then: someone who follows nobody and is followed by nobody hears
nothing from snailog otherwise. Gentle on purpose: once a week at most, early in the evening
where they are, only with something to look at, and off with one switch.

- The book of last month, in the first days of a month, for who made a few things in it.
- This week's challenge, on Friday, with the weekend ahead: for who hasn't been here for some
  days, and heard nothing from anyone else either.
"""

import datetime as dt
from collections import defaultdict
from collections.abc import Iterable

from django.db import transaction
from django.db.models import Exists, OuterRef, QuerySet
from django.utils import timezone

from apps.collection.models import Item
from apps.collection.queries import how_many
from apps.feed import challenges
from apps.modules.registry import Module
from apps.notifications import services
from apps.notifications.models import Device, Notification
from apps.users.models import User

AT = 18  # o'clock, theirs
PAUSE = dt.timedelta(days=6, hours=12)  # the same evening next week is a new one
AROUND = dt.timedelta(days=30)  # who hasn't opened the app since isn't called back
BOOK_DAYS, BOOK_OF = 7, 3  # in these days of a month; with this many creations at least
FRIDAY = 4
AWAY, QUIET = dt.timedelta(days=2), dt.timedelta(days=3)


@transaction.atomic
def remind(now: dt.datetime | None = None) -> int:
    """Those for whom it's evening now. Run every hour; returns how many were told."""
    now = now or timezone.now()
    evenings: dict[dt.date, list[int]] = defaultdict(list)
    for offset in range(-12 * 60, 14 * 60 + 1):
        there = now.astimezone(dt.UTC) + dt.timedelta(minutes=offset)
        if there.hour == AT:
            evenings[there.date()].append(offset)
    told = 0
    for day, offsets in evenings.items():
        if day.day <= BOOK_DAYS:
            told += _of_the_book(day, offsets, now)
        if day.weekday() == FRIDAY:
            told += _of_the_challenge(offsets, now)
    return told


def _people(offsets: Iterable[int], now: dt.datetime, **phone: object) -> QuerySet[User]:
    phones = Device.objects.filter(
        reminds=True, utc_offset__in=offsets, last_seen_at__gt=now - AROUND, **phone
    )
    return (
        User.objects.filter(is_active=True, pk__in=phones.values("user"))
        .exclude(notification_settings__reminders=False)
        .exclude(_heard(now - PAUSE, type__in=services.REMINDERS))
    )


def _heard(since: dt.datetime, **what: object) -> Exists:
    return Exists(
        Notification.objects.filter(recipient=OuterRef("pk"), created_at__gt=since, **what)
    )


def _of_the_book(day: dt.date, offsets: list[int], now: dt.datetime) -> int:
    end = day.replace(day=1)
    start = (end - dt.timedelta(days=1)).replace(day=1)
    zone, midnight = dt.timezone(dt.timedelta(minutes=offsets[0])), dt.time()
    month = f"{start:%Y-%m}"
    told = 0
    for module in Module.values:
        made = Item.objects.filter(
            module=module,
            kind=Item.Kind.CREATION,
            archived_at__isnull=True,
            published_at__gte=dt.datetime.combine(start, midnight, zone),
            published_at__lt=dt.datetime.combine(end, midnight, zone),
        )
        makers = (
            _people(offsets, now, app=module)
            .annotate(made=how_many(made, "owner"))
            .filter(made__gte=BOOK_OF)
        )
        payload = {"month": month}
        told += len(
            services.notify_many(
                makers, Notification.Type.MONTH_BOOK, module=module, payload=payload
            )
        )
    return told


def _of_the_challenge(offsets: list[int], now: dt.datetime) -> int:
    week = challenges.this_week()
    if week is None:
        return 0
    theme, begins = week.challenge, challenges.begins_at(week.monday)
    joined = Item.objects.filter(
        owner=OuterRef("pk"), tags__name=theme.tag, published_at__gte=begins
    )
    away = (
        _people(offsets, now, app=Module.JOURNALING)
        .exclude(pk__in=Device.objects.filter(last_seen_at__gt=now - AWAY).values("user"))
        .exclude(_heard(now - QUIET))
        .exclude(Exists(joined))
    )
    titles = {language: said["title"] for language, said in theme.words.items()}
    payload = {"tag": theme.tag, "titles": titles}
    return len(
        services.notify_many(
            away, Notification.Type.THIS_WEEK, module=Module.JOURNALING, payload=payload
        )
    )
