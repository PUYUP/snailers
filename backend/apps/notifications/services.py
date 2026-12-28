"""Writing, reading and delivering notifications."""

from collections.abc import Iterable
from typing import Any

from django.db import transaction
from django.db.models import Count, QuerySet
from django.utils import timezone
from django.utils.translation import get_language

from apps.collection.models import Item
from apps.live.models import LiveSession
from apps.notifications.models import Device, Notification, NotificationSettings
from apps.users.models import User

_UNSET: Any = object()

LIVE_NOW = frozenset(
    {
        Notification.Type.FOLLOWING_WENT_LIVE,
        Notification.Type.REMINDED_LIVE,
        Notification.Type.DISCOVERED_LIVE,
    }
)
# Which setting each type is under. What isn't here always rings (a moderator's word).
_SETTING = {
    Notification.Type.FOLLOWING_WENT_LIVE: "live",
    Notification.Type.REMINDED_LIVE: "live",
    Notification.Type.FOLLOWING_PLANNED_LIVE: "live",
    Notification.Type.PLANNED_LIVE_OFF: "live",
    Notification.Type.PLANNED_LIVE_SOON: "live",
    Notification.Type.DISCOVERED_LIVE: "discover",
    Notification.Type.FOLLOWING_PUBLISHED: "published",
    Notification.Type.LIKED: "reactions",
    Notification.Type.COLLECTED: "reactions",
    Notification.Type.STICKERED: "reactions",
    Notification.Type.FOLLOWED: "followers",
}


def notify(
    recipient: User,
    type: str,
    *,
    actor: User | None = None,
    item: Item | None = None,
    live_session: LiveSession | None = None,
    module: str | None = _UNSET,
    payload: dict[str, Any] | None = None,
) -> Notification | None:
    """One notification, pushed once the transaction commits. Nothing for what people do
    to their own things. `module` defaults to the item's (none without an item)."""
    if actor is not None and actor.pk == recipient.pk:
        return None
    [notification] = notify_many(
        [recipient],
        type,
        actor=actor,
        item=item,
        live_session=live_session,
        module=module,
        payload=payload,
    )
    return notification


def notify_many(
    recipients: Iterable[User],
    type: str,
    *,
    actor: User | None = None,
    item: Item | None = None,
    live_session: LiveSession | None = None,
    module: str | None = _UNSET,
    payload: dict[str, Any] | None = None,
) -> list[Notification]:
    if module is _UNSET:
        module = item.module if item is not None else None
    module = module or ""  # stored empty: not about one hobby
    created = Notification.objects.bulk_create(
        Notification(
            recipient=recipient,
            actor=actor,
            module=module,
            type=type,
            item=item,
            live_session=live_session,
            payload=payload or {},
        )
        for recipient in recipients
    )
    if created:
        ids = [str(notification.pk) for notification in created]
        transaction.on_commit(lambda: _push_later(ids))
    return created


def _push_later(ids: list[str]) -> None:
    from apps.notifications.tasks import send_push

    send_push.delay(ids)


def withdraw(recipient: User, type: str, *, actor: User, item: Item | None = None) -> None:
    """Take back an unread notification whose cause was undone (an unlike, an unfollow)."""
    Notification.objects.filter(
        recipient=recipient, type=type, actor=actor, item=item, read_at__isnull=True
    ).delete()


def notify_followers(actor: User, type: str, item: Item, **extra: Any) -> None:
    """Everyone following `actor`, about something they did with a public item."""
    if item.visibility != Item.Visibility.PUBLIC:
        return
    followers = User.objects.filter(following__followed=actor, is_active=True)
    if session := extra.get("live_session"):  # told already, as they asked to be
        followers = followers.exclude(
            pk__in=Notification.objects.filter(
                live_session=session, type=Notification.Type.REMINDED_LIVE
            ).values("recipient")
        )
    notify_many(followers, type, actor=actor, item=item, **extra)


# ------------------------------------------------------------------------- reading ----


def inbox(
    user: User, module: str | None = None, *, app: str | None = None
) -> QuerySet[Notification]:
    """Every notification; one hobby's (`module`); or an app's inbox (`app`): its hobby's
    plus those about no hobby in particular."""
    notifications = Notification.objects.filter(recipient=user)
    if module is not None:
        notifications = notifications.filter(module=module)
    elif app is not None:
        notifications = notifications.filter(module__in=[app, ""])
    return notifications.select_related("actor", "actor__profile", "item").prefetch_related(
        "item__photos"
    )


def unread_counts(user: User, *, app: str | None = None) -> tuple[int, dict[str, int]]:
    """Unread in all (or in an app's inbox), and unread per hobby."""
    rows = (
        inbox(user, app=app).filter(read_at__isnull=True).values("module").annotate(n=Count("pk"))
    )
    per_module = {row["module"]: row["n"] for row in rows if row["module"]}
    return sum(row["n"] for row in rows), per_module


def mark_read(
    user: User,
    ids: Iterable[str] | None = None,
    module: str | None = None,
    *,
    app: str | None = None,
) -> int:
    """Mark these, or all in the given inbox (see `inbox`), read."""
    unread = Notification.objects.filter(recipient=user, read_at__isnull=True)
    if ids is not None:
        unread = unread.filter(pk__in=list(ids))
    elif module is not None:
        unread = unread.filter(module=module)
    elif app is not None:
        unread = unread.filter(module__in=[app, ""])
    return unread.update(read_at=timezone.now())


# ------------------------------------------------------------------------- devices ----


def settings_of(user: User) -> NotificationSettings:
    """As they set them, or as they come (not saved until something is changed)."""
    return NotificationSettings.objects.filter(user=user).first() or NotificationSettings(user=user)


def wanted_on_phones(notifications: QuerySet[Notification]) -> list[Notification]:
    found = list(notifications)
    chosen = NotificationSettings.objects.in_bulk({one.recipient_id for one in found})

    def wanted(one: Notification) -> bool:
        setting = _SETTING.get(Notification.Type(one.type))
        theirs = chosen.get(one.recipient_id)
        return setting is None or theirs is None or getattr(theirs, setting)

    return [one for one in found if wanted(one)]


def register_device(
    user: User,
    token: str,
    platform: str,
    app: str | None = None,
    utc_offset: int | None = None,
) -> Device:
    """A token belongs to whoever signed in on that phone last, in that app."""
    device, _ = Device.objects.update_or_create(
        token=token,
        defaults={
            "user": user,
            "platform": platform,
            "app": app or "",
            "utc_offset": utc_offset,
            "language": get_language() or "en",
        },
    )
    return device


def devices_for(notification: Notification) -> QuerySet[Device]:
    """A hobby's notification goes to that hobby's app; one about no hobby (a new
    follower) to every app the person uses."""
    devices = Device.objects.filter(user_id=notification.recipient_id)
    if notification.module:
        devices = devices.filter(app__in=[notification.module, ""])
    return devices


def unregister_device(user: User, token: str) -> None:
    Device.objects.filter(user=user, token=token).delete()
