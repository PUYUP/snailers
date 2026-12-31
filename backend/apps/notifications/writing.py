"""
"Time to write", at an hour someone chose themselves: on the days they chose, by the clock of
wherever they are. Always, unless they'd rather not hear it on a day they wrote already.
Nothing but a word on the phone: the inbox doesn't keep it.
"""

import datetime as dt
from collections.abc import Iterable, Sequence
from functools import partial
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from django.db import transaction
from django.db.models import Max
from django.db.models.functions import Greatest
from django.utils import timezone, translation

from apps.collection.models import Item
from apps.journal.models import Page
from apps.modules.registry import Module
from apps.notifications import push, services, texts
from apps.notifications.models import Device, WritingReminder
from apps.users.models import User

AT = dt.time(20)  # as it comes, until they choose
EVERY_DAY = [1, 2, 3, 4, 5, 6, 7]  # 1 is Monday
LATE = dt.timedelta(minutes=30)  # after some trouble of ours: no longer the hour they chose
DAWN = dt.timedelta(hours=4)  # who writes after midnight writes about the day before
AT_ONCE = 100
GOOD_FOR = 2 * 60 * 60  # seconds: a phone that's off for longer needn't get it any more


def reminder_of(user: User, app: str) -> WritingReminder:
    """As they set it, or as it comes: off (not saved until something is chosen)."""
    mine = WritingReminder.objects.filter(user=user, app=app).first()
    return mine or WritingReminder(user=user, app=app, at=AT, days=EVERY_DAY)


def choose(
    user: User,
    app: str,
    *,
    enabled: bool,
    at: dt.time,
    days: Iterable[int],
    unless_written: bool = False,
    zone: str = "",
    utc_offset: int = 0,
) -> WritingReminder:
    mine = WritingReminder(
        user=user, app=app, at=at, days=sorted(set(days)), zone=zone, utc_offset=utc_offset
    )
    kept, _created = WritingReminder.objects.update_or_create(
        user=user,
        app=app,
        defaults={
            "at": mine.at,
            "days": mine.days,
            "unless_written": unless_written,
            "zone": zone,
            "utc_offset": utc_offset,
            "next_at": _next(mine, timezone.now()) if enabled else None,
        },
    )
    return kept


def moved(user: User, app: str, *, zone: str = "", utc_offset: int | None = None) -> None:
    """Their phone tells where it is now and then: eight o'clock is eight o'clock there."""
    if not zone and utc_offset is None:
        return
    with transaction.atomic():
        mine = WritingReminder.objects.select_for_update().filter(user=user, app=app).first()
        if mine is None:
            return
        before = _clock(mine)
        mine.zone, mine.utc_offset = zone, mine.utc_offset if utc_offset is None else utc_offset
        if _clock(mine) == before:
            return
        if mine.next_at is not None:
            mine.next_at = _next(mine, timezone.now())
        mine.save(update_fields=["zone", "utc_offset", "next_at"])


def _clock(mine: WritingReminder) -> dt.tzinfo:
    if mine.zone:
        try:
            return ZoneInfo(mine.zone)
        except ZoneInfoNotFoundError, ValueError, OSError:
            pass  # a name this server doesn't know: by how far it was ahead then
    return dt.timezone(dt.timedelta(minutes=mine.utc_offset))


def _next(mine: WritingReminder, after: dt.datetime) -> dt.datetime:
    clock = _clock(mine)
    today = after.astimezone(clock).date()
    for ahead in range(8):  # to the same day next week
        day = today + dt.timedelta(days=ahead)
        at = dt.datetime.combine(day, mine.at, clock).astimezone(dt.UTC)
        if at > after and day.isoweekday() in mine.days:
            return at
    raise ValueError("No day to remind on")  # the API asks for one at least


def rings_at(mine: WritingReminder) -> dt.datetime | None:
    """What to tell them: not an hour that will be left out because they wrote already."""
    at = mine.next_at
    if at is None or not mine.unless_written:
        return at
    last = _last_wrote([mine], at).get((mine.user_id, mine.app))
    return _next(mine, at) if _wrote_that_day(mine, last, at) else at


# ------------------------------------------------------------------------- telling ----


def tell(now: dt.datetime | None = None) -> int:
    """Those whose time it is. Run every minute; returns how many are told."""
    from apps.notifications.tasks import send_time_to_write

    now = now or timezone.now()
    told = 0
    while True:
        with transaction.atomic():
            due = list(
                WritingReminder.objects.select_for_update(skip_locked=True, of=("self",))
                .filter(next_at__lte=now)
                .select_related("user")
                .order_by("next_at")[:AT_ONCE]
            )
            if not due:
                return told
            wrote = _last_wrote([one for one in due if one.unless_written], now)
            ids = [
                one.pk
                for one in due
                if one.user.is_active
                and one.next_at is not None
                and now - one.next_at < LATE
                and not _wrote_that_day(one, wrote.get((one.user_id, one.app)), now)
            ]
            for one in due:
                one.next_at = _next(one, now)
            WritingReminder.objects.bulk_update(due, ["next_at"])
            if ids:
                transaction.on_commit(partial(send_time_to_write.delay, ids))
            told += len(ids)


def _last_wrote(due: Sequence[WritingReminder], now: dt.datetime) -> dict[Any, dt.datetime]:
    """By person and hobby: when they last made something, or wrote on a page of a digital
    journal. Of the last day and a bit: nothing older counts."""
    if not due:
        return {}
    since, people = now - dt.timedelta(days=1) - DAWN, {one.user_id for one in due}
    made = (
        Item.objects.filter(owner__in=people, kind__in=Item.MADE, updated_at__gte=since)
        .values("owner", "module")
        .annotate(last=Max(Greatest("created_at", "published_at")))
    )
    last = {(row["owner"], row["module"]): row["last"] for row in made}
    pages = (
        Page.objects.filter(owner__in=people, updated_at__gte=since)
        .values("owner")
        .annotate(last=Max("updated_at"))
    )
    for row in pages:
        key = (row["owner"], Module.JOURNALING.value)
        last[key] = max(row["last"], last.get(key, row["last"]))
    return last


def _wrote_that_day(one: WritingReminder, last: dt.datetime | None, at: dt.datetime) -> bool:
    if last is None:
        return False
    there = at.astimezone(_clock(one)).replace(tzinfo=None)
    morning = dt.datetime.combine((there - DAWN).date(), dt.time()) + DAWN
    return last.astimezone(_clock(one)).replace(tzinfo=None) >= morning


def send(ids: Iterable[int]) -> int:
    """To their phones with that hobby's app, each in its own language."""
    messages: list[tuple[Device, dict[str, Any]]] = []
    reminders = WritingReminder.objects.filter(pk__in=ids).in_bulk()
    phones = Device.objects.filter(user__in={one.user_id for one in reminders.values()})
    theirs: dict[Any, list[Device]] = {}
    for phone in phones:
        theirs.setdefault(phone.user_id, []).append(phone)
    for one in reminders.values():
        there = timezone.now().astimezone(_clock(one))
        for phone in theirs.get(one.user_id, []):
            if phone.app not in (one.app, ""):
                continue
            with translation.override(phone.language):
                title, body = texts.time_to_write(there)
            message = {
                "title": title,
                "body": body,
                "data": {"type": "time_to_write", "module": one.app},
                "ttl": GOOD_FOR,
                "tag": "time_to_write",
                "channel": push.MOMENTS,
            }
            messages.append((phone, message))
    return services.deliver(messages)
