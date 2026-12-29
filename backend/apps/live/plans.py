"""Live sessions told of in advance, and who wants to hear when they start."""

import datetime as dt
import uuid

from django.db import transaction
from django.db.models import Q
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import NotFound, ValidationError

from apps.core.api.errors import AlreadyThere
from apps.feed.models import Follow
from apps.live import queries
from apps.live.models import LiveBell, LiveReminder, LiveSession, PlannedLive
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.users.models import User

AT_ONCE = 5  # planned ones per person
AHEAD = dt.timedelta(days=60)
EARLY = dt.timedelta(hours=1)  # going live this long before is still that plan
SOON = dt.timedelta(minutes=15)


@transaction.atomic
def plan(
    owner: User, *, name: str, starts_at: dt.datetime, module: str, id: uuid.UUID | None = None
) -> PlannedLive:
    if id is not None and PlannedLive.objects.filter(pk=id).exists():
        raise AlreadyThere()  # before anything else: by now it may be too late to plan it
    now = timezone.now()
    if starts_at <= now:
        raise ValidationError({"starts_at": [_("Choose a time that is still to come.")]})
    if starts_at > now + AHEAD:
        raise ValidationError({"starts_at": [_("Choose a day in the next two months.")]})
    # One request of theirs at a time, so the limit holds.
    User.objects.select_for_update(no_key=True).get(pk=owner.pk)
    if queries.planned(owner).filter(owner=owner).count() >= AT_ONCE:
        raise ValidationError(_("You can plan %(at_once)s at a time.") % {"at_once": AT_ONCE})
    planned = PlannedLive.objects.create(
        id=id or uuid.uuid7(), owner=owner, name=name, starts_at=starts_at, module=module
    )
    notifications.notify_many(
        User.objects.filter(following__followed=owner, is_active=True),
        Notification.Type.FOLLOWING_PLANNED_LIVE,
        actor=owner,
        module=module,
        payload=_told(planned),
    )
    return planned


def _told(planned: PlannedLive) -> dict[str, str]:
    return {"planned": str(planned.pk), "name": planned.name}


@transaction.atomic
def call_off(planned: PlannedLive) -> None:
    """Whoever asked for a reminder hears that there's nothing to wait for."""
    waiting = list(User.objects.filter(pk__in=planned.reminders.values("user")))
    Notification.objects.filter(payload__planned=str(planned.pk), read_at__isnull=True).delete()
    notifications.notify_many(
        waiting,
        Notification.Type.PLANNED_LIVE_OFF,
        actor=planned.owner,
        module=planned.module,
        payload={"name": planned.name},
    )
    planned.delete()


def remind(user: User, planned: PlannedLive, *, on: bool) -> None:
    if planned.owner_id == user.pk:
        raise ValidationError(_("This one is yours: you'll hear a little before."))
    if on:
        LiveReminder.objects.get_or_create(plan=planned, user=user)
    else:
        LiveReminder.objects.filter(plan=planned, user=user).delete()


def ring(user: User, maker: User, *, on: bool) -> None:
    """Hear whenever they go live (`on`), or not any more. Who follows them does already."""
    if maker.pk == user.pk:
        raise ValidationError(_("You can't follow yourself."))
    if not on:
        LiveBell.objects.filter(maker=maker, user=user).delete()
    elif not Follow.objects.filter(follower=user, followed=maker).exists():
        LiveBell.objects.get_or_create(maker=maker, user=user)


def begin(session: LiveSession, planned_id: uuid.UUID | None = None) -> None:
    """Its maker went live: whoever asked for a reminder of this one, or of any, hears it
    now."""
    asked = Q(pk__in=LiveBell.objects.filter(maker=session.owner).values("user"))
    if (planned := _plan_of(session, planned_id)) is not None:
        planned.session = session
        planned.save(update_fields=["session"])
        asked |= Q(pk__in=planned.reminders.values("user"))
    told = Notification.objects.filter(live_session=session)
    notifications.notify_many(
        User.objects.filter(asked, is_active=True).exclude(pk__in=told.values("recipient")),
        Notification.Type.REMINDED_LIVE,
        actor=session.owner,
        item=session.creation,
        live_session=session,
    )


def _plan_of(session: LiveSession, planned_id: uuid.UUID | None) -> PlannedLive | None:
    mine = PlannedLive.objects.select_for_update().filter(
        owner=session.owner, session__isnull=True, module=session.creation.module
    )
    if planned_id is not None:
        planned = mine.filter(pk=planned_id).first()
        if planned is None:
            raise NotFound(_("That plan is gone."))
        return planned
    now = timezone.now()
    about_now = mine.filter(starts_at__gt=now - queries.LATE, starts_at__lte=now + EARLY)
    return about_now.order_by("starts_at").first()


def tell_makers(now: dt.datetime | None = None) -> int:
    """A little before the time: the maker's own reminder. Run every few minutes."""
    now = now or timezone.now()
    due = PlannedLive.objects.select_for_update(skip_locked=True, of=("self",)).filter(
        session__isnull=True,
        maker_told_at__isnull=True,
        starts_at__gt=now,
        starts_at__lte=now + SOON,
    )
    told = 0
    with transaction.atomic():
        for planned in due.select_related("owner"):
            planned.maker_told_at = now
            planned.save(update_fields=["maker_told_at"])
            notifications.notify(
                planned.owner,
                Notification.Type.PLANNED_LIVE_SOON,
                module=planned.module,
                payload=_told(planned) | {"waiting": planned.reminders.count()},
            )
            told += 1
    return told
