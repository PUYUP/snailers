"""Uses everything the server needs once, with the settings it really has."""

import secrets
import urllib.request
import uuid
from collections.abc import Callable
from datetime import timedelta
from typing import Any

from django.conf import settings
from django.core.cache import cache
from django.core.files.storage import default_storage
from django.core.mail import mailers
from django.core.management.base import BaseCommand, CommandError
from django.db import connection
from django.utils import timezone

from apps.core import backups, uploads
from apps.notifications import push
from apps.pro import plans, store


class _Missing(Exception):  # noqa: N818 (not an error: it runs)
    """Works without it, but it shouldn't stay that way."""


def _database() -> str:
    connection.ensure_connection()
    return f"PostgreSQL {connection.pg_version // 10000}"  # type: ignore[attr-defined]


def _redis() -> str:
    cache.set("check-production", "yes", 10)
    if cache.get("check-production") != "yes":
        raise RuntimeError("it doesn't remember what it was told")
    return ""


def _photos() -> str:
    """Everything a photo goes through: the app's PUT, reading its start, the move."""
    if not settings.MEDIA_SIGNED_BY_STORAGE:
        raise RuntimeError("MEDIA_S3_BUCKET isn't set: photos would be lost on every deploy")
    key = f"incoming/check-{secrets.token_hex(8)}.jpg"
    moved = key.replace("incoming/", "incoming/moved-")
    body = b"check"
    request = urllib.request.Request(  # noqa: S310 (the storage's own address)
        uploads.address(key, len(body)),
        data=body,
        method="PUT",
        headers={"Content-Type": uploads.CONTENT_TYPE},
    )
    try:
        urllib.request.urlopen(request, timeout=20).close()  # noqa: S310
        if uploads.head(key) != (body, len(body)):
            raise RuntimeError("what comes back isn't what was sent")
        uploads.move(key, moved)
        with urllib.request.urlopen(default_storage.url(moved), timeout=20) as answer:  # noqa: S310
            if answer.read() != body:
                raise RuntimeError("the signed address serves something else")
    finally:
        for name in (key, moved):
            default_storage.delete(name)
    return settings.MEDIA_S3_BUCKET


def _email() -> str:
    mailer: Any = mailers["smtp"]
    mailer.open()
    mailer.close()
    return f"signs in; mail comes from {settings.DEFAULT_FROM_EMAIL}"


def _backups() -> str:
    if not backups.is_configured():
        raise _Missing("BACKUP_S3_BUCKET isn't set: the database is never backed up")
    last = next(iter(backups.newest(1)), None)
    if last is None:
        raise _Missing("none yet: ./deploy.sh backup")
    if timezone.now() - last.at > timedelta(hours=14):
        raise _Missing(f"the last one is old: {last.name}")
    return f"last: {last.name}"


def _push() -> str:
    credentials = push.credentials()
    if credentials is None:
        raise _Missing("FCM_SERVICE_ACCOUNT_JSON isn't set: phones get no notifications")
    return credentials.project_id


def _google() -> str:
    if not settings.GOOGLE_CLIENT_ID:
        raise _Missing("GOOGLE_CLIENT_ID isn't set: nobody can continue with Google")
    return settings.GOOGLE_CLIENT_ID


def _errors() -> str:
    import sentry_sdk

    if not sentry_sdk.is_initialized():
        raise _Missing("SENTRY_DSN isn't set: nobody hears about errors")
    return ""


def _legal() -> str:
    if not settings.SUPPORT_EMAIL or settings.LEGAL_OPERATOR == "The snailog team":
        raise _Missing("LEGAL_OPERATOR and SUPPORT_EMAIL are on /privacy/, and the stores ask")
    return settings.LEGAL_OPERATOR


def _pro() -> str:
    selling = "on sale" if settings.PRO_ON_SALE else "not on sale"
    if plans.sound_on_sale():
        selling += ", with PRO + Recording"
    if not store.is_configured() or not settings.REVENUECAT_WEBHOOK_AUTH:
        raise _Missing(f"{selling}; without REVENUECAT_* nobody can buy it")
    store.sync(uuid.UUID(int=0))  # nobody's: only to see the key is taken
    return selling


class Command(BaseCommand):
    help = "Try the database, Redis, photo storage, email and the rest, as configured."

    def handle(self, *args: Any, **options: Any) -> None:
        checks: dict[str, Callable[[], str]] = {
            "Database": _database,
            "Redis": _redis,
            "Photos": _photos,
            "Email": _email,
            "Backups": _backups,
            "Push": _push,
            "Google": _google,
            "Errors": _errors,
            "Legal": _legal,
            "PRO": _pro,
        }
        broken = 0
        for name, check in checks.items():
            try:
                mark, said = "✓", check()
            except _Missing as missing:
                mark, said = "!", str(missing)
            except Exception as error:
                broken += 1
                mark, said = "✗", f"{type(error).__name__}: {error}"
            self.stdout.write(f"{mark} {name:<9} {said}")
        if broken:
            raise CommandError(f"{broken} of these don't work yet.")
