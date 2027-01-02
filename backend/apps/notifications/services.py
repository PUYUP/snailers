"""Writing, reading and delivering notifications."""

import datetime as dt
import logging
from collections import defaultdict
from collections.abc import Iterable
from typing import Any

from django.db import transaction
from django.db.models import Count, Q, QuerySet
from django.utils import timezone
from django.utils.translation import get_language

from apps.collection.models import Item
from apps.collection.queries import first_photos
from apps.comments.models import Comment
from apps.core.parallel import side_by_side
from apps.live.models import LiveSession
from apps.notifications import push
from apps.notifications.models import Device, Notification, NotificationSettings
from apps.people import rules
from apps.users.models import User

logger = logging.getLogger(__name__)

_UNSET: Any = object()
AT_ONCE = 100  # pushed by one task

LIVE_NOW = frozenset(
    {
        Notification.Type.FOLLOWING_WENT_LIVE,
        Notification.Type.REMINDED_LIVE,
        Notification.Type.DISCOVERED_LIVE,
        Notification.Type.INVITED_LIVE,
    }
)
# Which setting each type is under. What isn't here always rings (a moderator's word).
_SETTING: dict[str, str] = {
    Notification.Type.FOLLOWING_WENT_LIVE: "live",
    Notification.Type.REMINDED_LIVE: "live",
    Notification.Type.FOLLOWING_PLANNED_LIVE: "live",
    Notification.Type.PLANNED_LIVE_OFF: "live",
    Notification.Type.PLANNED_LIVE_SOON: "live",
    Notification.Type.INVITED_LIVE: "live",
    Notification.Type.ASKED_IN: "live",
    Notification.Type.DISCOVERED_LIVE: "discover",
    Notification.Type.INVITED: "published",
    Notification.Type.FOLLOWING_PUBLISHED: "published",
    Notification.Type.LIKED: "reactions",
    Notification.Type.COLLECTED: "reactions",
    Notification.Type.STICKERED: "reactions",
    Notification.Type.COMMENT_LIKED: "reactions",
    Notification.Type.COMMENTED: "comments",
    Notification.Type.REPLIED: "comments",
    Notification.Type.MENTIONED: "comments",
    Notification.Type.FOLLOWED: "followers",
    Notification.Type.MONTH_BOOK: "reminders",
    Notification.Type.THIS_WEEK: "reminders",
}
# Our own: only for phones with an app that knows them.
REMINDERS = frozenset(type for type, setting in _SETTING.items() if setting == "reminders")


# The inbox can be read by the same groups; whoever is live is one, met or not.
ABOUT = ("live", "published", "comments", "reactions", "followers")


def _types_about(about: str) -> list[str]:
    return [
        type
        for type, setting in _SETTING.items()
        if ("live" if setting == "discover" else setting) == about
    ]


# Where each comes in on the phone; what isn't here is news.
CHANNEL: dict[str, str] = {
    **dict.fromkeys(
        (*LIVE_NOW, Notification.Type.PLANNED_LIVE_SOON, Notification.Type.ASKED_IN), push.MOMENTS
    ),
    **dict.fromkeys(_types_about("comments"), push.COMMENTS),
}


def notify(
    recipient: User,
    type: str,
    *,
    actor: User | None = None,
    item: Item | None = None,
    live_session: LiveSession | None = None,
    comment: Comment | None = None,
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
        comment=comment,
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
    comment: Comment | None = None,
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
            comment=comment,
            payload=payload or {},
        )
        for recipient in recipients
    )
    if created:
        ids = [str(notification.pk) for notification in created]
        transaction.on_commit(lambda: _push_later(ids))
    return created


def _push_later(ids: list[str]) -> None:
    """A few at a time: someone with thousands of followers mustn't keep one worker busy for
    longer than it's allowed to."""
    from apps.notifications.tasks import send_push

    for at in range(0, len(ids), AT_ONCE):
        send_push.delay(ids[at : at + AT_ONCE])


def withdraw(
    recipient: User,
    type: str,
    *,
    actor: User,
    item: Item | None = None,
    comment: Comment | None = None,
) -> None:
    """Take back an unread notification whose cause was undone (an unlike, an unfollow)."""
    Notification.objects.filter(
        recipient=recipient,
        type=type,
        actor=actor,
        item=item,
        comment=comment,
        read_at__isnull=True,
    ).delete()


# What chosen people hear in place of what followers do.
_FOR_CHOSEN: dict[str, str] = {
    Notification.Type.FOLLOWING_WENT_LIVE: Notification.Type.INVITED_LIVE,
    Notification.Type.FOLLOWING_PUBLISHED: Notification.Type.INVITED,
}


def notify_followers(actor: User, type: str, item: Item, **extra: Any) -> None:
    """Everyone following `actor`, or the people they chose, about something they did with an
    item that's for them."""
    followers = rules.to_tell(item)
    if item.visibility == Item.Visibility.SELECTED:
        type = _FOR_CHOSEN[type]
    if type in LIVE_NOW:  # told already, as they asked to be; or it was hidden for a while
        told = Notification.objects.filter(live_session=extra["live_session"], type__in=LIVE_NOW)
        followers = followers.exclude(pk__in=told.values("recipient"))
    notify_many(followers, type, actor=actor, item=item, **extra)


# ------------------------------------------------------------------------- reading ----


def _told(user: User) -> QuerySet[Notification]:
    """All they're told, but not about what isn't for them by now: it became private, was
    taken down, or a live that was called off. It's there again once that is."""
    for_them = rules.open_to(user, item="item", owner="item__owner")
    still_shown = Q(item__taken_down_at__isnull=True) & for_them
    not_called_off = (
        Q(live_session__isnull=True)
        | Q(live_session__ended_at__isnull=True)
        | Q(item__published_at__isnull=False)
    )
    return Notification.objects.filter(
        Q(item__isnull=True) | Q(item__owner=user) | (still_shown & not_called_off),
        recipient=user,
    )


def inbox(
    user: User, module: str | None = None, *, app: str | None = None, about: str | None = None
) -> QuerySet[Notification]:
    """Every notification; one hobby's (`module`); or an app's inbox (`app`): its hobby's
    plus those about no hobby in particular. Of one group only with `about`."""
    notifications = _told(user)
    if about is not None:
        notifications = notifications.filter(type__in=_types_about(about))
    if module is not None:
        notifications = notifications.filter(module=module)
    elif app is not None:
        notifications = notifications.filter(module__in=[app, ""])
    return notifications.select_related(
        "actor", "actor__profile", "item", "comment"
    ).prefetch_related(first_photos("item__photos"))


def unread_counts(user: User, *, app: str | None = None) -> tuple[int, dict[str, int]]:
    """Unread in all (or in an app's inbox), and unread per hobby."""
    unread = _told(user).filter(read_at__isnull=True)
    if app is not None:
        unread = unread.filter(module__in=[app, ""])
    rows = list(unread.values("module").annotate(n=Count("pk")))
    per_module = {row["module"]: row["n"] for row in rows if row["module"]}
    return sum(row["n"] for row in rows), per_module


def mark_read(
    user: User,
    ids: Iterable[str] | None = None,
    module: str | None = None,
    *,
    app: str | None = None,
    until: dt.datetime | None = None,
) -> int:
    """Mark these read, or all in the given inbox (see `inbox`) that came before `until`."""
    unread = Notification.objects.filter(recipient=user, read_at__isnull=True)
    if ids is not None:
        unread = unread.filter(pk__in=list(ids))
    elif module is not None:
        unread = unread.filter(module=module)
    elif app is not None:
        unread = unread.filter(module__in=[app, ""])
    if ids is None and until is not None:
        unread = unread.filter(created_at__lte=until)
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
    reminds: bool = False,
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
            "reminds": reminds,
        },
    )
    return device


def with_devices(notifications: Iterable[Notification]) -> list[tuple[Notification, Device]]:
    """A hobby's notification goes to that hobby's app; one about no hobby (a new
    follower) to every app the person uses."""
    notifications = list(notifications)
    theirs: dict[Any, list[Device]] = defaultdict(list)
    for device in Device.objects.filter(user__in={one.recipient_id for one in notifications}):
        theirs[device.user_id].append(device)
    return [
        (one, device)
        for one in notifications
        for device in theirs[one.recipient_id]
        if (not one.module or device.app in (one.module, ""))
        and (device.reminds or one.type not in REMINDERS)
    ]


PHONES_AT_ONCE = 16


def deliver(messages: Iterable[tuple[Device, dict[str, Any]]]) -> int:
    """Pushes to phones, many at the same time: each is mostly waiting for Google. Returns how
    many went. A phone that doesn't have the app any more is forgotten."""

    def one(message: tuple[Device, dict[str, Any]]) -> Device | bool:
        device, what = message
        try:
            push.send(device.token, **what)
        except push.TokenGone:
            return device
        except OSError:  # network trouble: this one is lost, the inbox still has it
            logger.warning("push failed", exc_info=True)
            return False
        return True

    went = side_by_side(one, messages, at_once=PHONES_AT_ONCE)
    if gone := [device.pk for device in went if isinstance(device, Device)]:
        Device.objects.filter(pk__in=gone).delete()
    return went.count(True)


def unregister_device(user: User, token: str) -> None:
    Device.objects.filter(user=user, token=token).delete()
