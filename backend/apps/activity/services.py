"""Writing to the activity stream. Call `record` inside the change's own transaction."""

import datetime as dt
from collections.abc import Sequence
from typing import Any

from django.utils import timezone

from apps.activity.models import Activity
from apps.collection.models import Item
from apps.live.models import LiveSession
from apps.notifications import services as notifications
from apps.notifications.models import Notification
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
    """Something `actor` did with `item`, in the item's module. Their followers hear about
    it (if the item is public)."""
    activity = Activity.objects.create(
        actor=actor,
        module=item.module,
        type=type,
        item=item,
        live_session=live_session,
        occurred_at=occurred_at or timezone.now(),
        payload=payload or {},
    )
    if notice := _FOLLOWERS_HEAR.get(type):
        notifications.notify_followers(actor, notice, item, live_session=live_session)
    return activity


SHOWN_TOGETHER = dt.timedelta(hours=24)


def record_shown(actor: User, items: Sequence[Item]) -> None:
    """Materials and tools others can see from now on in the actor's drawer. What's added
    within a day joins the same card, so a big drawer doesn't fill the feed."""
    since = timezone.now() - SHOWN_TOGETHER
    for module in sorted({item.module for item in items}):
        new = [item for item in items if item.module == module]
        ids = [str(item.pk) for item in new]
        card = (
            Activity.objects.select_for_update()
            .filter(actor=actor, module=module, type=Activity.Type.SHOWED, occurred_at__gte=since)
            .order_by("-occurred_at")
            .first()
        )
        if card is None:
            record(actor, Activity.Type.SHOWED, new[0], payload={"items": ids})
        else:
            card.payload = {"items": [*card.payload.get("items", []), *ids]}
            card.save(update_fields=["payload"])


_FOLLOWERS_HEAR: dict[str, str] = {
    Activity.Type.PUBLISHED: Notification.Type.FOLLOWING_PUBLISHED,
    Activity.Type.FINISHED_LIVE: Notification.Type.FOLLOWING_PUBLISHED,
    Activity.Type.WENT_LIVE: Notification.Type.FOLLOWING_WENT_LIVE,
}
