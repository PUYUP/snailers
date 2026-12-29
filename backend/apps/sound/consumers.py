import json
import time
import uuid
from typing import Any
from urllib.parse import parse_qs

from asgiref.sync import sync_to_async
from channels.generic.websocket import AsyncWebsocketConsumer

from apps.sound import room
from apps.sound.tasks import ask_other_phones

UNAUTHORIZED = 4401
BAD_REQUEST = 4400
LONGEST = 4096  # characters in one message
A_SECOND, AT_ONCE = 10, 40  # messages of one phone


def _now() -> int:
    return time.time_ns() // 1_000_000


class RoomConsumer(AsyncWebsocketConsumer):
    """One phone of someone who records. It hears what their other phones say.

    From the app:
        {"type": "clock", "sent": …}      answered at once, to know how far its clock is off
        {"type": "open", "room": {…}}     come and listen; again every half minute
        {"type": "close", "room": id}     nobody else has to come any more
        {"type": "want", "room": id, "want": "go" | "pause" | "stop"}
        {"type": "say", "say": {…}}       passed on to the other phones as it is
    To the app: `clock`, `room` (null when it's closed), `want`, `said`, `left` when a phone
    went, and `handed` once a recording is there to be fetched (`handovers`), or `taken`."""

    group = ""

    async def connect(self) -> None:
        await self.accept()  # to close with a reason the app can act on
        user = self.scope.get("user")
        if user is None or not user.is_authenticated:
            await self.close(code=UNAUTHORIZED)
            return
        self.user_id = str(user.pk)
        try:
            self.device = str(uuid.UUID(self._asked("device")))
        except ValueError:
            await self.close(code=BAD_REQUEST)
            return
        self.left, self.counted_at = float(AT_ONCE), time.monotonic()
        self.group = room.group(self.user_id)
        await self.channel_layer.group_add(self.group, self.channel_name)
        await self._send({"type": "room", "room": await sync_to_async(room.current)(self.user_id)})
        about = self._asked("room")  # the one it listens for: what it missed
        if about and (wants := await sync_to_async(room.wants)(self.user_id, about)):
            await self._send({"type": "want", "room": about, "want": wants})

    def _asked(self, name: str) -> str:
        return (parse_qs(self.scope.get("query_string", b"").decode()).get(name) or [""])[0]

    async def disconnect(self, code: int) -> None:
        if not self.group:
            return
        await self.channel_layer.group_discard(self.group, self.channel_name)
        await self._tell({"type": "left", "from": self.device})

    def _too_fast(self) -> bool:
        now = time.monotonic()
        self.left = min(AT_ONCE, self.left + (now - self.counted_at) * A_SECOND)
        self.counted_at = now
        if self.left < 1:
            return True
        self.left -= 1
        return False

    async def receive(self, text_data: str | None = None, bytes_data: bytes | None = None) -> None:
        if not self.group or not text_data or len(text_data) > LONGEST or self._too_fast():
            return
        try:
            message = json.loads(text_data)
        except ValueError:
            return
        match message:
            case {"type": "clock", "sent": int(sent)}:
                await self._send({"type": "clock", "sent": sent, "now": _now()})
            case {"type": "open", "room": {"id": str(room_id), **more}} if len(room_id) == 36:
                now = {
                    "id": room_id,
                    "device": self.device,
                    "title": str(more.get("title") or "")[:200],
                    "ahead": more["ahead"] if isinstance(more.get("ahead"), int) else 0,
                }
                before = await sync_to_async(room.current)(self.user_id)
                await sync_to_async(room.keep)(self.user_id, now)
                await self._tell({"type": "room", "room": now})
                if before is None or before["id"] != room_id:
                    push = more.get("push")  # where this phone itself gets its news
                    await sync_to_async(ask_other_phones.delay)(
                        self.user_id, push if isinstance(push, str) else "", now["title"]
                    )
            case {"type": "close", "room": str(room_id)}:
                await sync_to_async(room.close)(self.user_id, room_id)
                await self._tell({"type": "room", "room": None})
            case {"type": "want", "room": str(room_id), "want": str(what)} if (
                len(room_id) == 36 and what in room.WANTS
            ):
                await sync_to_async(room.want)(self.user_id, room_id, what)
                await self._tell({"type": "want", "room": room_id, "want": what})
            case {"type": "say", "say": dict(say)}:
                await self._tell({"type": "said", "from": self.device, "say": say})

    async def _tell(self, message: dict[str, Any]) -> None:
        await self.channel_layer.group_send(
            self.group, {"type": "room.told", "by": self.channel_name, "message": message}
        )

    async def room_told(self, event: dict[str, Any]) -> None:
        if event["by"] != self.channel_name:
            await self._send(event["message"])

    async def _send(self, message: dict[str, Any]) -> None:
        await self.send(text_data=json.dumps(message))
