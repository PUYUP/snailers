"""How long a phone stays signed in, and what happens when it loses its connection."""

from typing import Any

from allauth.core import context
from allauth.headless import app_settings
from allauth.headless.tokens.strategies.jwt import internal
from allauth.headless.tokens.strategies.jwt.strategy import JWTTokenStrategy
from allauth.usersessions.internal import usersessionkit
from django.contrib.sessions.backends.base import SessionBase
from django.db import connection, transaction
from django.http import HttpRequest

# An app that asks again and again without ever getting the answer.
MOST_UNUSED = 5


class PhoneTokenStrategy(JWTTokenStrategy):
    """allauth's JWT tokens, for something that is carried around.

    A refresh token is replaced each time it's used. allauth takes the old one back at once:
    when the answer gets lost (a lift, an app the phone put to sleep) all the phone has is a
    token that no longer works, and somebody is signed out for no reason they can see. Here the
    old one works until the new one has been used, which shows that it arrived.

    A sign-in lasts as long as its refresh token, instead of the two weeks of a session.
    """

    def create_access_token_payload(self, request: HttpRequest) -> dict[str, Any] | None:
        _stay(request.session)
        return super().create_access_token_payload(request)

    def refresh_token(self, refresh_token: str) -> tuple[str, str] | None:
        payload = internal.decode_token(refresh_token, "refresh")
        if payload is None:
            return None
        with transaction.atomic():
            # Two at once would each forget the token of the other.
            with connection.cursor() as cursor:
                cursor.execute(
                    "SELECT pg_advisory_xact_lock(hashtext(%s))",
                    [f"refresh {internal.session_key_from_sid(payload['sid'])}"],
                )
            return self._refresh(refresh_token)

    def _refresh(self, refresh_token: str) -> tuple[str, str] | None:
        found = internal.validate_refresh_token(refresh_token)
        if found is None:
            return None
        user, session, payload = found
        works = internal.get_refresh_token_state(session)
        given = list(works)  # in the order they were given out
        for older in given[: given.index(payload["jti"])]:
            del works[older]
        for unused in list(works)[1:-MOST_UNUSED]:
            del works[unused]
        token = internal.create_refresh_token(user, session)
        _stay(session)
        session.save()
        usersessionkit.track_activity(context.request, user=user, session=session)
        return internal.create_access_token(user, session, self.get_claims(user)), token


def _stay(session: SessionBase) -> None:
    session.set_expiry(app_settings.JWT_REFRESH_TOKEN_EXPIRES_IN)
