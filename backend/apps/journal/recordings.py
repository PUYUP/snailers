"""How pages were made: recorded by the app while someone works on them, to be played again.

Everything is in a recording, also what was undone or thrown away, so others only get it when
its maker says so (`Post.making`)."""

import json
import threading
import zlib
from collections.abc import Sequence
from typing import Any

from django.db.models import Sum
from django.http import HttpRequest
from rest_framework.exceptions import ValidationError

from apps.collection.models import Item
from apps.journal import pictures
from apps.journal.models import Page, Post, Recording
from apps.journal.services import writing
from apps.users.models import User

MOST_PICTURES = 600
MAX_PIECE = 3 * 1024 * 1024  # gzipped
MAX_OPENED = 24 * 1024 * 1024
MAX_PAGE = 24 * 1024 * 1024  # all pieces of a page together, gzipped
AT_ONCE = 6 * 1024 * 1024  # in one answer
LONGEST_PAUSE = 60_000  # milliseconds without a change, until the clock stands still

# Opened it takes many times its size in memory: never several of them next to each other.
_one_open = threading.Lock()


def seconds_in(events: Sequence[Any]) -> int:
    """How long someone was at it: from the first change to the last one, where a pause counts
    for a minute at most, but not what the hand was drawing meanwhile. The app counts the same
    way (`secondsIn` in recording.dart)."""
    spent, last = 0, None
    for event in events:
        # What was there before it was recorded is no change.
        if not isinstance(event, dict) or event.get("all") is True:
            continue
        at, hand = _number(event.get("t")), _number(event.get("w"))
        if last is None:
            spent += min(hand, at)
        else:
            gap = max(0, at - last)
            hand = min(hand, gap)
            spent += hand + min(gap - hand, LONGEST_PAUSE)
        last = at
    return min(spent, 7 * 24 * 3_600_000) // 1000


def _number(value: Any) -> int:
    return max(0, int(value)) if isinstance(value, int) else 0


def keep(
    owner: User, page: str, key: str, *, began: int, data: bytes, names: Sequence[str]
) -> None:
    """One more piece. What's here already stays as it is, and of a page that was torn out
    nothing is kept."""
    seconds = _checked(data)
    with writing(owner):  # one after the other, and after the page itself
        if Recording.objects.filter(owner=owner, key=key).exists():
            return
        if Page.objects.filter(owner=owner, key=page, removed_at__isnull=False).exists():
            return
        mine = Recording.objects.filter(owner=owner, page=page)
        if (mine.aggregate(all=Sum("size"))["all"] or 0) + len(data) > MAX_PAGE:
            raise ValidationError({"data": ["This page has been recorded for long enough."]})
        Recording.objects.create(
            owner=owner,
            page=page,
            key=key,
            began=began,
            data=data,
            size=len(data),
            seconds=seconds,
            pictures=list(names),
        )


def _checked(data: bytes) -> int:
    """How long it took, if another phone can read it."""
    if len(data) > MAX_PIECE:
        raise ValidationError({"data": ["Too large."]})
    with _one_open:
        return seconds_in(_events(data))


def _events(data: bytes) -> list[Any]:
    """What happens in it, without filling up our memory."""
    wrong = ValidationError({"data": ["Not a recording."]})
    opener = zlib.decompressobj(wbits=31)
    try:
        opened = opener.decompress(data, MAX_OPENED)
        events = json.loads(opened).get("events") if opener.eof else None
    except (zlib.error, ValueError, AttributeError, RecursionError) as error:
        raise wrong from error
    if not isinstance(events, list):
        raise wrong
    return events


def of_page(
    owner: User, page: str, *, after: str = "", request: HttpRequest | None = None
) -> dict[str, Any]:
    """The pieces of a page in their order, from the one that comes after `after`, and where
    to get the pictures in them."""
    keys = list(Recording.objects.filter(owner=owner, page=page).values_list("key", "size"))
    at = next((n + 1 for n, (key, _) in enumerate(keys) if key == after), 0)
    now: list[str] = []
    size = 0
    for key, its in keys[at:]:
        if now and size + its > AT_ONCE:
            break
        now.append(key)
        size += its
    pieces = list(Recording.objects.filter(owner=owner, key__in=now))
    names = sorted({name for piece in pieces for name in piece.pictures})
    return {
        "pieces": [{"key": piece.key, "data": bytes(piece.data)} for piece in pieces],
        "pictures": pictures.addresses(owner, names, request),
        "more": at + len(now) < len(keys),
    }


def shown(
    item: Item, at: int, *, after: str = "", request: HttpRequest | None = None
) -> dict[str, Any] | None:
    """The same, of the page at that place in a post; None if others can't see it."""
    post = Post.objects.filter(creation=item, removed_at=None).select_related("owner").first()
    if post is None or not post.making:
        return None
    pages = [post.key, *(one["page"] for one in post.more)]
    if at >= len(pages):
        return None
    return of_page(post.owner, pages[at], after=after, request=request)
