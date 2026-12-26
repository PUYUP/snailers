"""
Live sessions for people who follow (almost) nobody yet: watching a page come together is
what snailog is about, and they'd never hear of one. Rare on purpose: once a day at most, by
day where they are, only for a session with something to see, and never again once they have
people of their own to follow.
"""

import datetime as dt

from django.db import transaction
from django.db.models import Count, Q
from django.utils import timezone

from apps.collection.models import Item
from apps.feed.models import Block, Follow, Report
from apps.live.models import LiveSession
from apps.notifications import services
from apps.notifications.models import Device, Notification
from apps.users.models import User

PHOTOS = 3  # something to see
ENOUGH = 3  # follows, after which they have their own
FROM, TO = 9, 21  # o'clock, theirs
PAUSE = dt.timedelta(hours=20)  # about the same time tomorrow is a new day
AROUND = dt.timedelta(days=30)  # who hasn't opened the app since isn't called back


def worth_telling(session: LiveSession) -> bool:
    """Public, still going, with photos, by someone who has shown work here before and has
    nothing to answer for: this goes to people who never asked for them."""
    creation = session.creation
    if (
        not session.is_live
        or creation.visibility != Item.Visibility.PUBLIC
        or creation.sensitive
        or creation.taken_down_at is not None
        or creation.archived_at is not None
        or session.updates.exclude(image="").count() < PHOTOS
    ):
        return False
    theirs = Item.objects.filter(owner=session.owner)
    return (
        theirs.filter(
            kind=Item.Kind.CREATION,
            published_at__isnull=False,
            visibility=Item.Visibility.PUBLIC,
        ).exists()
        and not theirs.filter(taken_down_at__isnull=False).exists()
        and not Report.objects.filter(item__owner=session.owner, resolved_at=None).exists()
    )


def newcomers(session: LiveSession, now: dt.datetime) -> list[User]:
    owner, module = session.owner, session.creation.module
    awake = [offset for offset in range(-12 * 60, 14 * 60 + 1) if _is_day(now, offset)]
    phones = Device.objects.filter(
        app__in=[module, ""], utc_offset__in=awake, last_seen_at__gt=now - AROUND
    )
    told = Notification.objects.filter(
        type=Notification.Type.DISCOVERED_LIVE, created_at__gt=now - PAUSE
    )
    return list(
        User.objects.filter(is_active=True, pk__in=phones.values("user"))
        .annotate(follows=Count("following"))
        .filter(follows__lt=ENOUGH)
        .exclude(pk=owner.pk)
        .exclude(notification_settings__discover=False)
        .exclude(pk__in=told.values("recipient"))
        .exclude(pk__in=Follow.objects.filter(followed=owner).values("follower"))
        .exclude(pk__in=Block.objects.filter(blocker=owner).values("blocked"))
        .exclude(pk__in=Block.objects.filter(blocked=owner).values("blocker"))
        .exclude(  # asked for a reminder of this one
            Q(pk__in=Notification.objects.filter(live_session=session).values("recipient"))
        )
    )


def _is_day(now: dt.datetime, offset: int) -> bool:
    return FROM <= (now.astimezone(dt.UTC) + dt.timedelta(minutes=offset)).hour < TO


@transaction.atomic
def offer(session_id: str, now: dt.datetime | None = None) -> int:
    session = (
        LiveSession.objects.select_for_update(of=("self",))
        .select_related("creation", "owner")
        .filter(pk=session_id, offered_at__isnull=True)
        .first()
    )
    if session is None or not worth_telling(session):
        return 0
    now = now or timezone.now()
    session.offered_at = now
    session.save(update_fields=["offered_at"])
    told = services.notify_many(
        newcomers(session, now),
        Notification.Type.DISCOVERED_LIVE,
        actor=session.owner,
        item=session.creation,
        live_session=session,
    )
    return len(told)
