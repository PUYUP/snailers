"""Writing to the activity stream. Call `record` inside the change's own transaction."""

import datetime as dt
from typing import Any

from django.utils import timezone

from apps.activity.models import Activity
from apps.collection.models import Item
from apps.live.models import LiveSession
from apps.users.models import User


def record(
    actor: User,
    type: str,
    item: Item,
    *,
    live_session: LiveSession | None = None,
    occurred_at: dt.datetime | None = None,
    payload: dict[str, Any] | None = None,
) -> Activity:
    """Something `actor` did with `item`, in the item's module."""
    return Activity.objects.create(
        actor=actor,
        module=item.module,
        type=type,
        item=item,
        live_session=live_session,
        occurred_at=occurred_at or timezone.now(),
        payload=payload or {},
    )
