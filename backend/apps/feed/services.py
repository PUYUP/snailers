"""Reactions and relationships between people: each write and the notification it sends,
in one transaction."""

from django.db import IntegrityError, transaction
from django.db.models import Q
from rest_framework.exceptions import ValidationError

from apps.collection.models import Item
from apps.feed.models import Block, Collect, Follow, Like, Sticker
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.users.models import User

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
        raise ValidationError("You can't follow yourself.")
    if Block.objects.filter(
        Q(blocker=user, blocked=target) | Q(blocker=target, blocked=user)
    ).exists():
        raise ValidationError("You can't follow someone you blocked or who blocked you.")
    _, created = Follow.objects.get_or_create(follower=user, followed=target)
    if created:
        notifications.notify(target, Notification.Type.FOLLOWED, actor=user)


@transaction.atomic
def unfollow(user: User, target: User) -> None:
    if Follow.objects.filter(follower=user, followed=target).delete()[0]:
        notifications.withdraw(target, Notification.Type.FOLLOWED, actor=user)


@transaction.atomic
def block(user: User, target: User) -> None:
    """Neither sees the other's creations, and neither follows the other anymore."""
    if target.pk == user.pk:
        raise ValidationError("You can't block yourself.")
    Block.objects.get_or_create(blocker=user, blocked=target)
    Follow.objects.filter(
        Q(follower=user, followed=target) | Q(follower=target, followed=user)
    ).delete()


def unblock(user: User, target: User) -> None:
    Block.objects.filter(blocker=user, blocked=target).delete()
