"""Subscriptions as RevenueCat knows them. It talks to the app stores; we only ask who has
the `pro` and `pro_sound` entitlements and until when, and keep the answer in `Membership`.

They know people by `User.id` alone: never send an email address or a name.
"""

import datetime as dt
import json
import logging
import urllib.error
import urllib.request
import uuid
from collections.abc import Iterable, Mapping
from typing import Any

from django.conf import settings
from django.db import transaction
from django.utils.dateparse import parse_datetime

from apps.pro.models import Membership
from apps.users.models import User

logger = logging.getLogger(__name__)

ENTITLEMENT = "pro"
SOUND = "pro_sound"  # comes with `pro`, never instead of it
_API = "https://api.revenuecat.com/v1/subscribers/"
_FOR_GOOD = dt.datetime(2999, 1, 1, tzinfo=dt.UTC)
_TIMEOUT = 15


def is_configured() -> bool:
    return bool(settings.REVENUECAT_SECRET_KEY)


def _ask(method: str, user_id: uuid.UUID) -> dict[str, Any]:
    request = urllib.request.Request(  # noqa: S310 (a fixed https address)
        f"{_API}{user_id}",
        method=method,
        headers={
            "Authorization": f"Bearer {settings.REVENUECAT_SECRET_KEY}",
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=_TIMEOUT) as response:  # noqa: S310
        return json.loads(response.read() or b"{}")


def _moment(value: str | None) -> dt.datetime | None:
    return parse_datetime(value) if value else None


def _plan(name: str) -> str:
    """From the names of the product and its base plan in the store."""
    if "year" in name or "annual" in name:
        return Membership.Plan.YEARLY
    return Membership.Plan.MONTHLY if "month" in name else ""


def _until(entitlement: Mapping[str, Any]) -> dt.datetime:
    expires = _moment(entitlement.get("expires_date"))
    # A payment that failed gets some extra days to be put right.
    grace = _moment(entitlement.get("grace_period_expires_date"))
    return max(expires, grace) if expires and grace else expires or _FOR_GOOD


def _membership(subscriber: Mapping[str, Any]) -> dict[str, Any] | None:
    """What to keep of their answer; None: never had PRO from a store."""
    entitlements = subscriber.get("entitlements") or {}
    # PRO + Sound is all of PRO: what lasts longest says how it is.
    some = [one for one in map(entitlements.get, (ENTITLEMENT, SOUND)) if one is not None]
    if not some:
        return None
    entitlement = max(some, key=_until)
    sound = entitlements.get(SOUND)
    product, base_plan = (
        entitlement.get(key) or "" for key in ("product_identifier", "product_plan_identifier")
    )
    subscriptions = subscriber.get("subscriptions") or {}
    bought = subscriptions.get(product) or subscriptions.get(f"{product}:{base_plan}") or {}
    return {
        "until": _until(entitlement),
        "sound_until": _until(sound) if sound is not None else None,
        "store": bought.get("store") or "unknown",
        "plan": _plan(f"{product} {base_plan}".lower()),
        "renews": bool(bought)
        and not bought.get("unsubscribe_detected_at")
        and not bought.get("refunded_at"),
        "trial": bought.get("period_type") == "trial",
    }


def sync(user_id: uuid.UUID) -> None:
    """Make our record what the store says now. Raises OSError when they can't be reached."""
    if not is_configured():
        return
    said = _membership(_ask("GET", user_id).get("subscriber") or {})
    with transaction.atomic():
        # One at a time, and nothing for who has left meanwhile.
        if not User.objects.select_for_update().filter(pk=user_id).exists():
            return
        kept = Membership.objects.filter(user_id=user_id).first()
        if said is None:
            # Taken to another account. What we gave ourselves stays.
            if kept is not None and kept.store:
                kept.delete()
            return
        if kept is not None and not kept.store and kept.until >= said["until"]:
            # A longer gift stays; what's bought on top of it counts all the same.
            sound = said["sound_until"]
            if sound is not None and (kept.sound_until is None or kept.sound_until < sound):
                kept.sound_until = sound
                kept.save(update_fields=["sound_until"])
            return
        Membership.objects.update_or_create(user_id=user_id, defaults=said)


def forget(user_id: uuid.UUID) -> None:
    if not is_configured():
        return
    try:
        _ask("DELETE", user_id)
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise


def people_in(event: Mapping[str, Any]) -> set[uuid.UUID]:
    """Everyone of ours an event is about."""

    def names() -> Iterable[Any]:
        for key in ("app_user_id", "original_app_user_id"):
            yield event.get(key)
        for key in ("aliases", "transferred_from", "transferred_to"):
            several = event.get(key)
            yield from several if isinstance(several, list) else ()

    ids = set()
    for name in names():
        try:
            ids.add(uuid.UUID(name))
        except ValueError, TypeError, AttributeError:
            continue  # their own, for who isn't signed in
    return set(User.objects.filter(pk__in=ids).values_list("pk", flat=True))
