"""Choosing who something is for, asking to come in, and circles to choose from."""

import uuid
from collections.abc import Collection, Iterable
from typing import NamedTuple

from django.db import transaction
from django.db.models import Q
from django.shortcuts import get_object_or_404
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import ValidationError

from apps.collection.models import Item
from apps.collection.services import ONLY_CREATIONS_CHOOSE
from apps.core.api.errors import AlreadyThere
from apps.feed.queries import nothing_between
from apps.live import realtime
from apps.live.models import LiveSession
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.people import queries, rules
from apps.people.models import MOST_GUESTS, Circle, CircleMember, Guest
from apps.users.models import User

MOST_CIRCLES, MOST_IN_CIRCLE = 50, 200


def _plain(handles: Iterable[str]) -> set[str]:
    return {handle.strip().removeprefix("@").lower() for handle in handles}


def _named(owner: User, handles: Iterable[str]) -> list[User]:
    """Whoever isn't there any more, or is blocked, is left out without a word."""
    names = _plain(handles)
    return list(queries.others(owner).filter(profile__handle__in=names)) if names else []


# ------------------------------------------------------------------------- guests ----


def _live_of(item: Item) -> LiveSession | None:
    return LiveSession.objects.filter(creation=item, ended_at__isnull=True).first()


@transaction.atomic
def choose(
    item: Item,
    *,
    add: Collection[str] = (),
    add_all: bool = False,
    take_off: Collection[str] = (),
    tell: bool = True,
) -> None:
    """Who `item` is for, when it's for chosen people. By their usernames: who may see it from
    now on, asked for or not (`add`; `add_all`: everyone who asks now), and who may not (any
    more). Who's new hears it, unless `tell` is off: then the caller does that."""
    item = Item.objects.select_for_update(no_key=True, of=("self",)).get(pk=item.pk)
    if item.kind not in Item.MADE:
        raise ValidationError(_(ONLY_CREATIONS_CHOOSE))
    of_it = Guest.objects.filter(item=item)
    listed = {guest.person_id: guest for guest in of_it}
    live = _live_of(item)
    new = _named(item.owner, add)
    come = [listed[one.pk] for one in new if one.pk in listed]
    if add_all:
        asking = (guest for guest in listed.values() if guest.state == Guest.State.ASKED)
        room = MOST_GUESTS - sum(guest.state == Guest.State.IN for guest in listed.values())
        come += sorted(asking, key=lambda guest: guest.created_at)[: max(0, room)]
    come = list(dict.fromkeys(come))
    come = [guest for guest in come if guest.state != Guest.State.IN]
    first = [one for one in new if one.pk not in listed]
    inside = sum(guest.state == Guest.State.IN for guest in listed.values())
    if inside + len(come) + len(first) > MOST_GUESTS:
        raise ValidationError(_("You can choose %(most)s people.") % {"most": MOST_GUESTS})
    Guest.objects.bulk_create(Guest(item=item, person=one, state=Guest.State.IN) for one in first)
    Guest.objects.filter(pk__in=[guest.pk for guest in come]).update(
        state=Guest.State.IN, created_at=timezone.now()
    )
    _put_out(item, list(of_it.filter(person__profile__handle__in=_plain(take_off))), live)
    if tell:
        _welcome(item, live, [one.pk for one in first] + [guest.person_id for guest in come])
    if live is not None:
        realtime.announce(live.pk)


def _put_out(item: Item, guests: list[Guest], live: LiveSession | None) -> None:
    """Who was chosen by mistake, before there was anything to see, can still ask."""
    seen = live is not None or item.published_at is not None
    out = [guest.pk for guest in guests if seen or guest.state == Guest.State.ASKED]
    Guest.objects.filter(pk__in=out).update(state=Guest.State.OUT)
    Guest.objects.filter(pk__in=[guest.pk for guest in guests]).exclude(pk__in=out).delete()
    Notification.objects.filter(
        item=item,
        recipient__in=[guest.person_id for guest in guests],
        type__in=(Notification.Type.INVITED, Notification.Type.INVITED_LIVE),
        read_at__isnull=True,
    ).delete()
    if live is not None and guests:
        realtime.look_again(live.pk)


def _welcome(item: Item, live: LiveSession | None, people: list[uuid.UUID]) -> None:
    if not people or item.visibility != Item.Visibility.SELECTED:
        return
    if live is None and (item.published_at is None or item.archived_at is not None):
        return  # nothing to see yet: they hear it when there is
    notifications.notify_many(
        User.objects.filter(pk__in=people, is_active=True),
        Notification.Type.INVITED_LIVE if live else Notification.Type.INVITED,
        actor=item.owner,
        item=item,
        live_session=live,
    )


def tell_chosen(item: Item) -> None:
    """It's for chosen people by now: those of them who didn't hear of it yet, do."""
    told = Notification.objects.filter(
        item=item, type__in=(Notification.Type.INVITED, Notification.Type.INVITED_LIVE)
    )
    let_in = Guest.objects.filter(item=item, state=Guest.State.IN)
    _welcome(
        item,
        _live_of(item),
        list(let_in.exclude(person__in=told.values("recipient")).values_list("person", flat=True)),
    )


# --------------------------------------------------------------------------- door ----


class Door(NamedTuple):
    """Where a link leads whoever may not (yet) see what's behind it."""

    item: Item
    state: str  # of `STATES`
    live: LiveSession | None


OPEN, SHUT, ASKING, REFUSED = "open", "shut", "asking", "refused"
STATES = (OPEN, SHUT, ASKING, REFUSED)
_AT = {Guest.State.ASKED: ASKING, Guest.State.OUT: REFUSED}


def door(viewer: User, pk: uuid.UUID) -> Door:
    """`pk`: of a creation, or of the live it's made in. Nobody finds one to what's private,
    or to what is between them and its maker (a block)."""
    live = Q(live_session__isnull=False, live_session__ended_at__isnull=True)
    items = Item.objects.filter(
        Q(pk=pk) | Q(live_session__pk=pk),
        Q(published_at__isnull=False) | live,
        nothing_between(viewer),
        kind__in=Item.MADE,
        archived_at__isnull=True,
        taken_down_at__isnull=True,
        owner__is_active=True,
    ).exclude(visibility=Item.Visibility.PRIVATE)
    item = get_object_or_404(items.select_related("owner", "owner__profile"))
    state = SHUT
    if Item.objects.filter(rules.open_to(viewer), pk=item.pk).exists():
        state = OPEN
    elif item.visibility == Item.Visibility.SELECTED:
        guest = Guest.objects.filter(item=item, person=viewer).first()
        state = _AT[Guest.State(guest.state)] if guest else SHUT
    return Door(item, state, _live_of(item))


@transaction.atomic
def ask(viewer: User, pk: uuid.UUID) -> Door:
    """Ask to come in. Once: who isn't let in can't go on asking."""
    at = door(viewer, pk)
    if at.state != SHUT or at.item.visibility != Item.Visibility.SELECTED:
        return at
    profile = getattr(viewer, "profile", None)
    if profile is None or not profile.handle:
        raise ValidationError(_("Choose a username first, so they know who's asking."))
    _guest, new = Guest.objects.get_or_create(
        item=at.item, person=viewer, defaults={"state": Guest.State.ASKED}
    )
    if new:
        notifications.notify(
            at.item.owner,
            Notification.Type.ASKED_IN,
            actor=viewer,
            item=at.item,
            live_session=at.live,
        )
        if at.live is not None:
            realtime.announce(at.live.pk, realtime.ASKED)
    return door(viewer, pk)


@transaction.atomic
def ask_no_more(viewer: User, pk: uuid.UUID) -> None:
    at = door(viewer, pk)
    gone, _rows = Guest.objects.filter(
        item=at.item, person=viewer, state=Guest.State.ASKED
    ).delete()
    if gone:
        notifications.withdraw(
            at.item.owner, Notification.Type.ASKED_IN, actor=viewer, item=at.item
        )
        if at.live is not None:
            realtime.announce(at.live.pk, realtime.ASKED)


def part(user: User, other: User) -> None:
    """One of them blocked the other: neither is a guest of the other's, or in a circle."""
    for one, another in ((user, other), (other, user)):
        Guest.objects.filter(person=one, item__owner=another).delete()
        CircleMember.objects.filter(person=one, circle__owner=another).delete()


# ------------------------------------------------------------------------ circles ----


@transaction.atomic
def save_circle(
    owner: User,
    circle: Circle | None,
    *,
    id: uuid.UUID | None = None,
    name: str | None = None,
    add: Collection[str] = (),
    take_off: Collection[str] = (),
) -> Circle:
    """A new one, or changes to `circle`. People by their usernames."""
    User.objects.select_for_update(no_key=True).get(pk=owner.pk)  # one at a time: the limits
    if circle is None:
        if id is not None and Circle.objects.filter(pk=id).exists():
            raise AlreadyThere()
        if Circle.objects.filter(owner=owner).count() >= MOST_CIRCLES:
            raise ValidationError(_("You can have %(most)s groups.") % {"most": MOST_CIRCLES})
        circle = Circle(owner=owner) if id is None else Circle(pk=id, owner=owner)
    if name is not None:
        circle.name = name
    circle.save()
    if take_off:
        circle.members.filter(person__profile__handle__in=_plain(take_off)).delete()
    CircleMember.objects.bulk_create(
        [CircleMember(circle=circle, person=one) for one in _named(owner, add)],
        ignore_conflicts=True,
    )
    if circle.members.count() > MOST_IN_CIRCLE:
        raise ValidationError(_("A group can have %(most)s people.") % {"most": MOST_IN_CIRCLE})
    return circle
