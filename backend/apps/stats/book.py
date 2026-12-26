"""What a journal book of a month or a year is made of: every creation finished in it, with
its photos, what it was made with, and the moments of its live session. The app lays out the
pages. Never what anything cost or where it was bought."""

import datetime as dt
from typing import Any

from django.db.models import Prefetch, QuerySet

from apps.collection.models import Item, Usage
from apps.live.models import LiveSession, active_minutes
from apps.stats.queries import Hobby, Period
from apps.users.models import User


def creations(
    me: User, module: str | None, start: dt.date, end: dt.date, zone: dt.timezone
) -> QuerySet[Item]:
    """Oldest first, private ones too: it's their own book."""
    return (
        Hobby(me, module)
        .creations(Period(start, end, zone))
        .filter(archived_at__isnull=True)
        .select_related("live_session")
        .prefetch_related(
            "photos",
            "live_session__updates",
            Prefetch(
                "materials_used",
                queryset=Usage.objects.filter(reversal__isnull=True)
                .select_related("material")
                .prefetch_related("material__photos")
                .order_by("occurred_at"),
                to_attr="active_usages",
            ),
        )
        .order_by("published_at", "pk")
    )


def session_of(creation: Item) -> LiveSession | None:
    session: LiveSession | None = getattr(creation, "live_session", None)
    return session if session and session.ended_at else None


def usages_of(creation: Item) -> list[Usage]:
    return getattr(creation, "active_usages", [])


def minutes_of(creation: Item) -> int:
    """As written down, or else what its live session measured."""
    session = session_of(creation)
    if creation.minutes_spent or session is None or session.ended_at is None:
        return creation.minutes_spent
    moments = [
        *(update.created_at for update in session.updates.all()),
        *(usage.occurred_at for usage in usages_of(creation)),
    ]
    return round(active_minutes(session.started_at, session.ended_at, moments))


def made_with(creation: Item) -> list[dict[str, Any]]:
    """Each material and tool once, however often it was reached for; tools last."""
    found: dict[Any, dict[str, Any]] = {}
    for usage in usages_of(creation):
        one = found.setdefault(usage.material_id, {"item": usage.material, "quantity": None})
        if usage.quantity is not None:
            one["quantity"] = (one["quantity"] or 0) + usage.quantity
    return sorted(found.values(), key=lambda one: one["item"].kind == Item.Kind.DURABLE)
