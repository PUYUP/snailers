from typing import Any

from channels.db import database_sync_to_async
from channels.generic.websocket import AsyncJsonWebsocketConsumer

from apps.live import queries, realtime
from apps.users.models import User

UNAUTHORIZED = 4401
NOT_FOUND = 4404


@database_sync_to_async
def _open(user: User, session_id: str) -> tuple[bool, bool]:
    """Whether `user` may watch the session, and whether it's theirs."""
    session = queries.reachable(user).filter(pk=session_id).only("owner_id").first()
    return session is not None, session is not None and session.owner_id == user.pk


class LiveConsumer(AsyncJsonWebsocketConsumer):
    """One watcher (or the maker) of one live session. Receives events only."""

    counted = False
    mine = False

    async def connect(self) -> None:
        user = self.scope.get("user")
        if user is None or not user.is_authenticated:
            await self._refuse(UNAUTHORIZED)
            return
        self.session_id = str(self.scope["url_route"]["kwargs"]["session_id"])
        allowed, self.mine = await _open(user, self.session_id)
        if not allowed:
            await self._refuse(NOT_FOUND)
            return
        self.group = realtime.group(self.session_id)
        await self.channel_layer.group_add(self.group, self.channel_name)
        await self.accept()
        if not self.mine:  # the maker isn't one of the people watching
            self.counted = True
            count = await database_sync_to_async(realtime.change_watchers)(self.session_id, 1)
            await self.channel_layer.group_send(
                self.group, {"type": "live.event", "event": "watchers", "watchers": count}
            )
        else:
            count = await database_sync_to_async(realtime.watchers)(self.session_id)
            await self.send_json({"type": "watchers", "watchers": count})

    async def _refuse(self, code: int) -> None:
        """Accept, then close with a reason the app can act on (an expired token is
        refreshed, a missing session isn't retried). Refusing the handshake itself
        would only reach the app as HTTP 403."""
        await self.accept()
        await self.close(code=code)

    async def disconnect(self, code: int) -> None:
        group = getattr(self, "group", None)
        if group is None:
            return
        await self.channel_layer.group_discard(group, self.channel_name)
        if self.counted:
            count = await database_sync_to_async(realtime.change_watchers)(self.session_id, -1)
            await self.channel_layer.group_send(
                group, {"type": "live.event", "event": "watchers", "watchers": count}
            )

    async def receive_json(self, content: Any, **kwargs: Any) -> None:
        """Watchers only listen; anything sent is ignored (writes go over REST)."""

    async def live_look_again(self, message: dict[str, Any]) -> None:
        """Who it's for has changed: whoever it isn't for any more hears nothing more."""
        allowed, _mine = await _open(self.scope["user"], self.session_id)
        if not allowed:
            await self.close(code=NOT_FOUND)

    async def live_event(self, message: dict[str, Any]) -> None:
        if message["event"] == realtime.ASKED and not self.mine:
            return
        event = {"type": message["event"], "watchers": message.get("watchers", 0)}
        if sticker := message.get("sticker"):
            event["sticker"] = sticker
        await self.send_json(event)
