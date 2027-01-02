"""Finding people: to look at what they make, or to choose them."""

import uuid
from collections.abc import Sequence
from typing import Any

from django.db.models import (
    Case,
    Count,
    Exists,
    F,
    IntegerField,
    OuterRef,
    Q,
    QuerySet,
    Value,
    When,
    Window,
)
from django.db.models.functions import RowNumber

from apps.collection.models import Item
from apps.collection.sharing import standing
from apps.comments.queries import reachable_people
from apps.feed.models import Follow
from apps.people.models import Circle, Guest
from apps.users.models import User


def _with_follows(people: QuerySet[User], viewer: User) -> QuerySet[Any]:
    return people.annotate(
        is_following=Exists(Follow.objects.filter(follower=viewer, followed=OuterRef("pk"))),
        follows_me=Exists(Follow.objects.filter(follower=OuterRef("pk"), followed=viewer)),
    )


def others(viewer: User) -> QuerySet[Any]:
    """With a username, and nobody blocked either way."""
    return _with_follows(reachable_people(viewer).exclude(pk=viewer.pk), viewer)


def known(viewer: User) -> QuerySet[User]:
    """Those they follow or who follow them, by name: the first to choose from."""
    near = others(viewer).filter(Q(is_following=True) | Q(follows_me=True))
    return near.order_by("-is_following", "name", "profile__handle")


def find(viewer: User, words: str) -> QuerySet[User]:
    """By a part of their name or username. Who never showed anything to everyone is found by
    their whole username only, unless one of the two follows the other: nobody comes across
    someone who keeps to themselves."""
    words = " ".join(words.split()).removeprefix("@")
    if not words:
        return known(viewer)
    handle = words.lower()
    everyones = Item.objects.filter(
        standing(), owner=OuterRef("pk"), visibility=Item.Visibility.PUBLIC
    )
    part = Q(profile__handle__contains=handle) | Q(name__icontains=words)
    meets = Q(is_following=True) | Q(follows_me=True) | Q(Exists(everyones))
    place = Case(
        When(profile__handle=handle, then=Value(0)),
        When(profile__handle__startswith=handle, then=Value(1)),
        When(name__istartswith=words, then=Value(2)),
        default=Value(3),
        output_field=IntegerField(),
    )
    return (
        others(viewer)
        .filter(Q(profile__handle=handle) | (part & meets))
        .annotate(place=place)
        .order_by("place", "-is_following", "profile__handle")
    )


def guests(item: Item, state: str, words: str = "") -> QuerySet[Guest]:
    """Who asked first comes first; of who's let in the newest."""
    of_it = Guest.objects.filter(item=item, state=state, person__is_active=True)
    if words := " ".join(words.split()).removeprefix("@"):
        of_it = of_it.filter(
            Q(person__profile__handle__contains=words.lower()) | Q(person__name__icontains=words)
        )
    first = ("created_at", "pk") if state == Guest.State.ASKED else ("-created_at", "-pk")
    return of_it.select_related("person", "person__profile").order_by(*first)


def circles(owner: User) -> QuerySet[Circle]:
    return Circle.objects.filter(owner=owner).order_by("name", "pk")


def in_circle(circle: Circle, owner: User) -> QuerySet[User]:
    """Who's in it, without those they can't reach any more."""
    return others(owner).filter(pk__in=circle.members.values("person")).order_by("name", "pk")


def first_in_circles(
    circles: Sequence[Circle], owner: User, few: int
) -> dict[uuid.UUID, tuple[int, list[User]]]:
    """Of each of these: how many are in it, and the first `few`. One query for all of them."""
    of = F("in_circles__circle")
    rows = (
        others(owner)
        .filter(in_circles__circle__in=circles)
        .annotate(
            of_circle=of,
            place=Window(RowNumber(), partition_by=of, order_by=("name", "pk")),
            many=Window(Count("pk"), partition_by=of),
        )
        .filter(place__lte=few)
        .order_by("of_circle", "place")
    )
    found: dict[uuid.UUID, tuple[int, list[User]]] = {}
    for person in rows:
        found.setdefault(person.of_circle, (person.many, []))[1].append(person)
    return found
