"""
Live sessions in real time: everyone watching a session holds a WebSocket
(`/ws/live/<id>/`, `consumers.LiveConsumer`) and hears when something changes: a new
photo or note, a material used, the status, the end. Messages are small ("changed",
with the watcher count); the app then reloads the session over REST, so the socket
never has to repeat the API's rules about who sees what.

Writes stay on REST; their services call `announce` (after the commit).
"""

import uuid
from typing import Any

from asgiref.sync import async_to_sync
from channels.layers import get_channel_layer
from django.core.cache import cache
from django.db import transaction

from apps.live import shown

WATCHERS_TTL = 6 * 60 * 60  # a forgotten count (a crashed server) goes after a while


def group(session_id: uuid.UUID | str) -> str:
    return f"live.{uuid.UUID(str(session_id)).hex}"


def _watchers_key(session_id: uuid.UUID | str) -> str:
    return f"live:watchers:{uuid.UUID(str(session_id)).hex}"


def watchers(session_id: uuid.UUID | str) -> int:
    """How many people other than the maker have the session open right now."""
    return max(0, int(cache.get(_watchers_key(session_id), 0)))


def change_watchers(session_id: uuid.UUID | str, by: int) -> int:
    key = _watchers_key(session_id)
    cache.add(key, 0, WATCHERS_TTL)
    try:
        count = cache.incr(key, by)
    except ValueError:  # expired in between
        cache.set(key, max(0, by), WATCHERS_TTL)
        count = max(0, by)
    cache.touch(key, WATCHERS_TTL)
    return max(0, count)


def send(session_id: uuid.UUID | str, event: str, **data: Any) -> None:
    """Right now, to everyone with the session open."""
    layer = get_channel_layer()
    if layer is None:
        return
    message = {"type": "live.event", "event": event, "watchers": watchers(session_id), **data}
    async_to_sync(layer.group_send)(group(session_id), message)


ASKED = "asked"  # someone wants to come in, or doesn't any more: only its maker hears that


def look_again(session_id: uuid.UUID | str) -> None:
    """Once it's committed: it isn't for everyone any more who has it open. Each connection
    sees for itself whether it may go on."""

    def tell() -> None:
        layer = get_channel_layer()
        if layer is not None:
            async_to_sync(layer.group_send)(group(session_id), {"type": "live.look_again"})

    transaction.on_commit(tell)


def announce(session_id: uuid.UUID | str, event: str = "changed") -> None:
    """Once the current transaction commits: something about the session changed."""

    def tell() -> None:
        shown.changed(uuid.UUID(str(session_id)))
        send(session_id, event)

    transaction.on_commit(tell)
