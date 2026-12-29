"""Two phones of one person: one with the pictures, and one that listens close to the paper.

Both hold a WebSocket (`/ws/sound/`, `consumers.RoomConsumer`). The main phone opens a room
and says every half minute that it's still there; a phone that opens snailog meanwhile asks
whether it should listen (`GET /sound/room/`). What they tell each other after that (pause,
how loud it is, the battery) is passed on as it is and never kept. Only what the main phone
wants last (`wants`) is: a phone without a connection hears it once it's back.
"""

import uuid
from typing import Any

from asgiref.sync import async_to_sync
from channels.layers import get_channel_layer
from django.core.cache import cache

STAYS = 100  # seconds, without a word from the main phone
WANTS = ("go", "pause", "stop")
_WANTED = 3 * 24 * 60 * 60  # seconds that's remembered


def group(user_id: uuid.UUID | str) -> str:
    return f"sound.{uuid.UUID(str(user_id)).hex}"


def _key(user_id: uuid.UUID | str) -> str:
    return f"sound:room:{uuid.UUID(str(user_id)).hex}"


def current(user_id: uuid.UUID | str) -> dict[str, Any] | None:
    return cache.get(_key(user_id))


def keep(user_id: uuid.UUID | str, room: dict[str, Any]) -> None:
    cache.set(_key(user_id), room, STAYS)


def close(user_id: uuid.UUID | str, room_id: str) -> None:
    """Unless another one was opened since."""
    if (now := current(user_id)) and now["id"] == room_id:
        cache.delete(_key(user_id))


def _wanted(user_id: uuid.UUID | str, room_id: str) -> str:
    return f"sound:want:{uuid.UUID(str(user_id)).hex}:{room_id}"


def want(user_id: uuid.UUID | str, room_id: str, what: str) -> None:
    cache.set(_wanted(user_id, room_id), what, _WANTED)


def wants(user_id: uuid.UUID | str, room_id: str) -> str | None:
    """What the main phone wants of the one that listens."""
    return cache.get(_wanted(user_id, room_id)) if room_id else None


def tell(user_id: uuid.UUID | str, message: dict[str, Any]) -> None:
    """To all their phones that have it open, from here."""
    if layer := get_channel_layer():
        told = {"type": "room.told", "by": "", "message": message}
        async_to_sync(layer.group_send)(group(user_id), told)
