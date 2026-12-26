"""Who sees which creations in the feed, and the data a feed card needs."""

import datetime as dt
import uuid
from typing import Any

from django.contrib.postgres.aggregates import ArrayAgg
from django.contrib.postgres.fields import ArrayField
from django.db.models import (
    CharField,
    Count,
    Exists,
    F,
    IntegerField,
    OuterRef,
    Prefetch,
    Q,
    QuerySet,
    Subquery,
    Value,
)
from django.db.models.functions import Coalesce
from django.utils import timezone

from apps.collection.models import Item, ItemPhoto, Usage
from apps.collection.sharing import shared_items
from apps.feed.models import Block, Collect, Follow, Hide, Like, Sticker
from apps.users.models import User


def reachable_creations(viewer: User) -> QuerySet[Item]:
    """Shared creations (public or unlisted) the viewer may see and react to: not from
    someone they blocked or who blocked them, and not hidden or reported by them."""
    return (
        shared_items()
        .filter(kind=Item.Kind.CREATION)
        .exclude(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .exclude(pk__in=Hide.objects.filter(user=viewer).values("item"))
    )


def reachable_gear(viewer: User) -> QuerySet[Item]:
    """Shared materials and tools the viewer may see, by the same rules."""
    return (
        shared_items()
        .exclude(kind=Item.Kind.CREATION)
        .exclude(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .exclude(pk__in=Hide.objects.filter(user=viewer).values("item"))
    )


def drawer(viewer: User, owner: User) -> QuerySet[Item]:
    """What a maker shows of the materials and tools they have, newest there first."""
    return (
        reachable_gear(viewer)
        .filter(owner=owner, visibility=Item.Visibility.PUBLIC, status=Item.Status.ACTIVE)
        .prefetch_related("photos")
        .order_by("-shown_at", "-pk")
    )


def drawer_tags(viewer: User, owner: User, most: int = 8) -> list[dict[str, Any]]:
    """The hashtags on what's in the drawer, most used first."""
    tagged = (
        drawer(viewer, owner)
        .order_by()
        .filter(tags__isnull=False)
        .values("tags__name")
        .annotate(count=Count("pk", distinct=True))
        .order_by("-count", "tags__name")
    )
    return [{"name": tag["tags__name"], "count": tag["count"]} for tag in tagged[:most]]


def seen_on(viewer: User, gear: Item, most: int = 12) -> QuerySet[Item]:
    """The public creations a material or tool was used in, newest first."""
    used = Usage.objects.filter(material=gear, reversal__isnull=True).values("creation")
    return (
        feed(viewer).filter(pk__in=used).prefetch_related("photos").order_by("-published_at")[:most]
    )


def openable_creations(viewer: User) -> QuerySet[Item]:
    """Those, and every published creation of the viewer's own, even a private one: the
    page of a creation is the same for its maker."""
    return Item.objects.filter(
        Q(pk__in=reachable_creations(viewer).values("pk"))
        | Q(
            owner=viewer,
            kind=Item.Kind.CREATION,
            published_at__isnull=False,
            archived_at__isnull=True,
        )
    )


def feed(viewer: User) -> QuerySet[Item]:
    """The stream: public creations, newest first."""
    return reachable_creations(viewer).filter(visibility=Item.Visibility.PUBLIC)


def _count(model: type[Like] | type[Collect]) -> Coalesce:
    per_item = (
        model.objects.filter(item=OuterRef("pk"))
        .values("item")
        .annotate(total=Count("pk"))
        .values("total")
    )
    return Coalesce(Subquery(per_item, output_field=IntegerField()), 0)


def _sticker_kinds(viewer: User | None = None) -> Coalesce:
    """The kind of every sticker on it (or only the viewer's), as an array."""
    stuck = Sticker.objects.filter(item=OuterRef("pk"))
    if viewer is not None:
        stuck = stuck.filter(user=viewer)
    kinds = stuck.order_by().values("item").annotate(kinds=ArrayAgg("kind")).values("kinds")
    field = ArrayField(CharField())
    return Coalesce(Subquery(kinds, output_field=field), Value([], output_field=field))


def for_cards(items: QuerySet[Item], viewer: User) -> QuerySet[Item]:
    """Everything a feed card shows, in a fixed number of queries."""
    # django-stubs doesn't know taggit's manager; taggit supports prefetching it.
    return (
        items.select_related("owner", "owner__profile", "live_session")
        .prefetch_related(  # type: ignore[misc]
            "photos",
            "tags",
            Prefetch(
                "materials_used",
                queryset=Usage.objects.filter(reversal__isnull=True)
                .select_related("material", "part")
                .prefetch_related("material__photos")
                .order_by("occurred_at"),
                to_attr="active_usages",
            ),
        )
        .annotate(
            like_count=_count(Like),
            collect_count=_count(Collect),
            liked=Exists(Like.objects.filter(item=OuterRef("pk"), user=viewer)),
            stuck=_sticker_kinds(),
            stuck_by_me=_sticker_kinds(viewer),
            collected=Exists(Collect.objects.filter(item=OuterRef("pk"), user=viewer)),
        )
    )


SUGGEST_DAYS = 30
SUGGEST_UNTIL = 3  # follows: after that they find their own way


def suggested_makers(viewer: User, module: str | None = None) -> QuerySet[User]:
    """Makers to follow, for someone who follows (almost) nobody: those who share and go live
    these days. Nobody they blocked, or who blocked them, or with a creation taken down."""
    if Follow.objects.filter(follower=viewer).count() >= SUGGEST_UNTIL:
        return User.objects.none()
    since = timezone.now() - dt.timedelta(days=SUGGEST_DAYS)
    shown = feed(viewer).filter(sensitive=False)
    if module:
        shown = shown.filter(module=module)
    recent = shown.filter(owner=OuterRef("pk"), published_at__gte=since).order_by()

    def total(items: QuerySet[Item]) -> Coalesce:
        counted = items.values("owner").annotate(n=Count("pk")).values("n")
        return Coalesce(Subquery(counted, output_field=IntegerField()), 0)

    return (
        User.objects.filter(is_active=True, profile__handle__isnull=False)
        .exclude(pk=viewer.pk)
        .exclude(pk__in=Follow.objects.filter(follower=viewer).values("followed"))
        .exclude(pk__in=Item.objects.filter(taken_down_at__isnull=False).values("owner"))
        .select_related("profile")
        .annotate(
            creations=total(recent),
            lives=total(recent.filter(live_session__finished=True)),
        )
        .filter(creations__gt=0, pk__in=shown.filter(photos__isnull=False).values("owner"))
        .order_by(F("lives").desc(), F("creations").desc(), "pk")
    )


def taste_of(makers: list[User], viewer: User, each: int = 2) -> dict[uuid.UUID, list[ItemPhoto]]:
    """The covers of each maker's newest creations."""
    taste: dict[uuid.UUID, list[ItemPhoto]] = {}
    for maker in makers:
        items = (
            feed(viewer)
            .filter(owner=maker, sensitive=False)
            .filter(Exists(ItemPhoto.objects.filter(item=OuterRef("pk"))))
            .order_by("-published_at")
            .prefetch_related("photos")[:each]
        )
        taste[maker.pk] = [item.photos.all()[0] for item in items]
    return taste
