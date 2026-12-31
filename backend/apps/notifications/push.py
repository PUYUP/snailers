"""
Push delivery through Firebase Cloud Messaging (HTTP v1), without extra dependencies.

Configure with `FCM_SERVICE_ACCOUNT_JSON`: the whole service-account key file Firebase
gives you (Project settings > Service accounts > Generate new private key), as one env
value. Without it push is off and notifications only show in the app.
"""

import json
import logging
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from functools import cache
from typing import Any

import jwt
from django.conf import settings
from django.core.cache import cache as django_cache

logger = logging.getLogger(__name__)

_SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
_CACHE_KEY = "notifications:fcm-access-token"
_TIMEOUT = 10  # seconds per request
_asking = threading.Lock()

# Where it comes in on an Android phone, each with its own switch in the phone's settings. The
# app makes them (`push_service.dart`); in one that didn't, everything comes in at one place.
MOMENTS = "moments"  # that can't wait: over the screen
COMMENTS = "comments"  # someone speaks to them: as well
NEWS = "news"  # with a sound, but not in the way


@dataclass(frozen=True)
class Credentials:
    project_id: str
    client_email: str
    private_key: str
    token_uri: str


class TokenGone(Exception):  # noqa: N818 (a fact about the token, not an error of ours)
    """The device's token is no longer valid (app removed, token rotated): forget it."""


@cache
def credentials() -> Credentials | None:
    raw = settings.FCM_SERVICE_ACCOUNT_JSON
    if not raw:
        return None
    key = json.loads(raw)
    return Credentials(
        project_id=key["project_id"],
        client_email=key["client_email"],
        private_key=key["private_key"],
        token_uri=key.get("token_uri", "https://oauth2.googleapis.com/token"),
    )


def is_configured() -> bool:
    return credentials() is not None


def _post(url: str, data: bytes, headers: dict[str, str]) -> dict[str, Any]:
    request = urllib.request.Request(url, data=data, headers=headers, method="POST")  # noqa: S310 (fixed https URLs)
    with urllib.request.urlopen(request, timeout=_TIMEOUT) as response:  # noqa: S310
        return json.loads(response.read() or b"{}")


def _access_token(creds: Credentials) -> str:
    """An OAuth token for FCM, from a JWT signed with the service account's key; cached
    until shortly before it expires."""
    cached = django_cache.get(_CACHE_KEY)
    if cached:
        return str(cached)
    with _asking:  # once, for all that are being sent right now
        return str(django_cache.get(_CACHE_KEY) or _new_access_token(creds))


def _new_access_token(creds: Credentials) -> str:
    now = int(time.time())
    assertion = jwt.encode(
        {
            "iss": creds.client_email,
            "scope": _SCOPE,
            "aud": creds.token_uri,
            "iat": now,
            "exp": now + 3600,
        },
        creds.private_key,
        algorithm="RS256",
    )
    body = urllib.parse.urlencode(
        {"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion}
    ).encode()
    answer = _post(creds.token_uri, body, {"Content-Type": "application/x-www-form-urlencoded"})
    token = str(answer["access_token"])
    django_cache.set(_CACHE_KEY, token, max(int(answer.get("expires_in", 3600)) - 120, 60))
    return token


def send(
    token: str,
    *,
    title: str,
    body: str,
    data: dict[str, str],
    image: str | None = None,
    ttl: int | None = None,
    tag: str | None = None,
    channel: str = NEWS,
) -> None:
    """One message to one device; `ttl`: seconds after which a phone that was off needn't
    get it anymore; `tag`: it takes the place of the one with the same tag that's still there.
    Raises TokenGone for a token FCM no longer knows."""
    creds = credentials()
    if creds is None:
        return
    place = {
        "channel_id": channel,
        # Phones from before there were channels.
        "notification_priority": "PRIORITY_DEFAULT" if channel == NEWS else "PRIORITY_HIGH",
    }
    android: dict[str, Any] = {"priority": "high", "notification": place}
    apns: dict[str, Any] = {"payload": {"aps": {"sound": "default"}}, "headers": {}}
    if ttl is not None:
        android["ttl"] = f"{ttl}s"
        apns["headers"]["apns-expiration"] = str(int(time.time()) + ttl)
    if tag is not None:
        place["tag"] = tag
        apns["headers"]["apns-collapse-id"] = tag
    notification = {"title": title, "body": body}
    if image:
        notification["image"] = image
    message = {
        "message": {
            "token": token,
            "notification": notification,
            "data": data,
            "android": android,
            "apns": apns,
        }
    }
    url = f"https://fcm.googleapis.com/v1/projects/{creds.project_id}/messages:send"
    headers = {
        "Authorization": f"Bearer {_access_token(creds)}",
        "Content-Type": "application/json; charset=utf-8",
    }
    try:
        _post(url, json.dumps(message).encode(), headers)
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        if error.code == 404 or "UNREGISTERED" in detail or "registration token" in detail:
            raise TokenGone(token) from error
        logger.warning("FCM refused a message", extra={"status": error.code, "detail": detail})
