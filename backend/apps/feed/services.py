"""Reactions and relationships between people: each write and the notification it sends,
in one transaction."""

from collections.abc import Iterable

from django.conf import settings
from django.core.mail import EmailMessage
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.urls import reverse
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import ValidationError

from apps.collection import services as collection
from apps.collection.models import Item
from apps.feed.models import Block, Collect, Follow, Hide, Like, Report, Sticker, TagFollow
from apps.journal import made as made_things
from apps.journal.models import Made
from apps.live.models import LiveBell
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.users.models import User

NAMELESS = "A collector"  # what a report calls someone without a name
_NOTICE = {Like: Notification.Type.LIKED, Collect: Notification.Type.COLLECTED}


@transaction.atomic
def react(user: User, item: Item, model: type[Like] | type[Collect], *, on: bool) -> None:
    """Like or collect (`on`), or take it back. Idempotent either way. Taking it back also
    takes back the notification, if the maker hasn't read it yet."""
    if on:
        try:
            with transaction.atomic():
                model.objects.create(user=user, item=item)
        except IntegrityError:
            return  # already done
        notifications.notify(item.owner, _NOTICE[model], actor=user, item=item)
    elif model.objects.filter(user=user, item=item).delete()[0]:
        notifications.withdraw(item.owner, _NOTICE[model], actor=user, item=item)


@transaction.atomic
def stick(user: User, item: Item, kind: str, *, on: bool) -> None:
    """Put a sticker on a creation (`on`), or peel it off. Idempotent either way. However
    many someone sticks on, it's one notification until the maker has read it."""
    notice = Notification.Type.STICKERED
    if not on:
        Sticker.objects.filter(user=user, item=item, kind=kind).delete()
        if not Sticker.objects.filter(user=user, item=item).exists():
            notifications.withdraw(item.owner, notice, actor=user, item=item)
        return
    _, created = Sticker.objects.get_or_create(user=user, item=item, kind=kind)
    if created:
        notifications.withdraw(item.owner, notice, actor=user, item=item)
        notifications.notify(
            item.owner, notice, actor=user, item=item, payload={"sticker": str(kind)}
        )


@transaction.atomic
def follow(user: User, target: User) -> None:
    if target.pk == user.pk:
        raise ValidationError(_("You can't follow yourself."))
    if Block.objects.filter(
        Q(blocker=user, blocked=target) | Q(blocker=target, blocked=user)
    ).exists():
        raise ValidationError(_("You can't follow someone you blocked or who blocked you."))
    _follow, created = Follow.objects.get_or_create(follower=user, followed=target)
    if created:
        LiveBell.objects.filter(maker=target, user=user).delete()  # they'll hear it anyway
        notifications.notify(target, Notification.Type.FOLLOWED, actor=user)


@transaction.atomic
def unfollow(user: User, target: User) -> None:
    if Follow.objects.filter(follower=user, followed=target).delete()[0]:
        notifications.withdraw(target, Notification.Type.FOLLOWED, actor=user)


MOST_TAGS = 100


def follow_tag(user: User, name: str) -> None:
    mine = TagFollow.objects.filter(user=user)
    if not mine.filter(name=name).exists() and mine.count() >= MOST_TAGS:
        raise ValidationError(_("You can't follow more hashtags than this."))
    TagFollow.objects.get_or_create(user=user, name=name)


def unfollow_tag(user: User, name: str) -> None:
    TagFollow.objects.filter(user=user, name=name).delete()


@transaction.atomic
def block(user: User, target: User) -> None:
    """Neither sees the other's creations, and neither follows the other anymore."""
    if target.pk == user.pk:
        raise ValidationError(_("You can't block yourself."))
    Block.objects.get_or_create(blocker=user, blocked=target)
    Follow.objects.filter(
        Q(follower=user, followed=target) | Q(follower=target, followed=user)
    ).delete()
    LiveBell.objects.filter(Q(user=user, maker=target) | Q(user=target, maker=user)).delete()


def unblock(user: User, target: User) -> None:
    Block.objects.filter(blocker=user, blocked=target).delete()


@transaction.atomic
def report(
    user: User, target: Item | Made | User, *, reason: str, note: str = "", site: str = ""
) -> Report:
    """Flag something shared (which also hides it for them) or a person. Reporting the same
    again before anyone looked changes the first report. `site`: this server's address, for
    the link in the moderators' email."""
    item = target if isinstance(target, Item) else None
    made = target if isinstance(target, Made) else None
    person = target if isinstance(target, User) else target.owner
    if person.pk == user.pk:
        raise ValidationError(_("You can't report what's yours."))
    still_open = Report.objects.filter(
        item=item, made=made, person=person, resolved_at__isnull=True
    )
    known = still_open.exists()
    subject = item.name if item else person.name or NAMELESS
    if made:
        subject = f"{made.get_kind_display()} of {subject}"
    sent, _created = still_open.update_or_create(
        user=user,
        item=item,
        made=made,
        person=person,
        defaults={"reason": reason, "note": note, "subject": subject[:200]},
    )
    if item:
        Hide.objects.get_or_create(user=user, item=item)
    # Once for each thing, not for everyone who reports it. A child's safety always.
    if not known or reason == Report.Reason.CHILD_SAFETY:
        transaction.on_commit(lambda: _tell_moderators(sent, site), robust=True)
    return sent


def _tell_moderators(report: Report, site: str) -> None:
    """Which kind of thing and why; the rest stays behind the admin's sign-in."""
    if not settings.SUPPORT_EMAIL:
        return
    urgent = "URGENT: " if report.reason == Report.Reason.CHILD_SAFETY else ""
    about = report.item or report.made
    what = about.get_kind_display().lower() if about else "person"
    why = report.get_reason_display().lower()
    link = site + reverse("admin:feed_report_change", args=[report.pk])
    EmailMessage(
        subject=f"[snailog] {urgent}A {what} was reported: {why}",
        body=f"Someone reported a {what}: {why}.\n\nTake a look and decide:\n{link}\n",
        to=[settings.SUPPORT_EMAIL],
    ).send()


@transaction.atomic
def act_on(reports: Iterable[Report], moderator: User, *, suspending: bool = False) -> None:
    """Agree with the reports: what was reported is taken down, a person suspended (and
    with `suspending`, whose item it was)."""
    for one in reports:
        if one.item:
            collection.take_down(one.item, moderator, reason=one.reason)
        if one.made:
            made_things.take_down(one.made)
        if suspending or (one.item is None and one.made is None):
            suspend(one.person)
        _resolve(one, Report.Outcome.REMOVED)


@transaction.atomic
def dismiss(reports: Iterable[Report]) -> None:
    """Nothing wrong with what was reported."""
    for one in reports:
        _resolve(one, Report.Outcome.KEPT)


def _resolve(one: Report, outcome: Report.Outcome) -> None:
    """This one and every other open report of the same."""
    Report.objects.filter(
        Q(pk=one.pk) | Q(item=one.item, made=one.made, person=one.person, resolved_at__isnull=True)
    ).update(resolved_at=timezone.now(), outcome=outcome)


def suspend(person: User) -> None:
    """They can't sign in, and nobody sees what they shared. Nothing is deleted: tick
    "active" in the admin to let them back."""
    if person.is_staff:
        raise ValidationError(_("Someone of the team can't be suspended from here."))
    person.is_active = False
    person.save(update_fields=["is_active"])
