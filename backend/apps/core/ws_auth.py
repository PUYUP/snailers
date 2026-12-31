"""Sign-in for WebSockets: the same JWT access token as the REST API.

Browsers can't set headers on a WebSocket, so the token comes as `?token=…`. Use wss://
only (it would be in plain text otherwise) and keep access tokens short-lived.
"""

from typing import Any
from urllib.parse import parse_qs

from channels.db import database_sync_to_async
from django.contrib.auth.models import AnonymousUser


@database_sync_to_async
def _user_for(token: str) -> Any:
    from allauth.headless.tokens.strategies.jwt import internal

    from apps.core.api.authentication import is_here

    result = internal.validate_access_token(token)
    if result is None or not is_here(result.user):
        return AnonymousUser()
    return result.user


class JWTAuthMiddleware:
    def __init__(self, app: Any) -> None:
        self.app = app

    async def __call__(self, scope: dict[str, Any], receive: Any, send: Any) -> Any:
        query = parse_qs(scope.get("query_string", b"").decode())
        token = (query.get("token") or [""])[0]
        scope = {**scope, "user": await _user_for(token) if token else AnonymousUser()}
        return await self.app(scope, receive, send)
