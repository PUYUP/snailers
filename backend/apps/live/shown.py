"""A session as everyone but its maker sees it.

It's the same for all of them, and whenever the maker adds something they all ask for it in
the same few seconds. So it's put together once after each change, not once for each who
watches. Whether somebody may see it at all is looked up every time, as always (`queries`)."""

import uuid
from collections.abc import Callable
from typing import Any

from django.core.cache import cache

# What changes without being told (a material that's private now) is late by this at most.
KEPT_FOR = 10  # seconds
_CHANGE_TTL = 6 * 60 * 60


def _change_key(session_id: uuid.UUID) -> str:
    return f"live:change:{session_id.hex}"


def changed(session_id: uuid.UUID) -> None:
    """What was put together before is of no use any more."""
    cache.set(_change_key(session_id), uuid.uuid4().hex, _CHANGE_TTL)


def to_others(session_id: uuid.UUID, host: str, make: Callable[[], dict[str, Any]]) -> Any:
    # Which change it's about is read first: what changes while it's made goes under another.
    change = cache.get(_change_key(session_id), "")
    return cache.get_or_set(f"live:shown:{session_id.hex}:{change}:{host}", make, KEPT_FOR)
