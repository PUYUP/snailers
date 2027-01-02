"""Who sees which creations in the feed, and the data a feed card needs."""

import datetime as dt
import uuid
from collections import defaultdict
from collections.abc import Iterable, Sequence
from typing import Any

from django.contrib.postgres.aggregates import ArrayAgg
from django.contrib.postgres.fields import ArrayField
from django.db.models import (
    CharField,
    Count,
    Exists,
    F,
    OuterRef,
    Prefetch,
    Q,
    QuerySet,
    Subquery,
    Value,
    Window,
)
from django.db.models.functions import Coalesce, RowNumber
from django.utils import timezone

from apps.collection.models import Item, ItemPhoto, Usage
from apps.collection.queries import first_of_each, first_photos, how_many
from apps.collection.sharing import shared, standing
from apps.comments import queries as comments
from apps.core.models import UUIDTaggedItem
from apps.feed.models import Block, Collect, Follow, Hide, Like, QuietTag, Sticker, TagFollow
from apps.people import rules
from apps.sound.models import Share
from apps.users.models import User


def nothing_between(viewer: User) -> Q:
    """Not from someone they blocked or who blocked them, and not hidden or reported by them."""
    return (
        ~Q(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        & ~Q(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
        & ~Q(pk__in=Hide.objects.filter(user=viewer).values("item"))
    )


# Published, all of them: said outright, PostgreSQL knows the index of the feed fits.
_PUBLISHED = Q(kind__in=Item.MADE, published_at__isnull=False)


def reachable_creations(viewer: User) -> QuerySet[Item]:
    """Creations the viewer may see and react to: public or unlisted, and those for followers
    or chosen people if they're one of them."""
    seen = standing() & rules.open_to(viewer)
    return Item.objects.filter(seen, _PUBLISHED, nothing_between(viewer))


def reachable_gear(viewer: User) -> QuerySet[Item]:
    """Shared materials and tools the viewer may see, by the same rules."""
    return Item.objects.filter(shared(), ~Q(kind__in=Item.MADE), nothing_between(viewer))


def drawer(viewer: User, owner: User) -> QuerySet[Item]:
    """What a maker shows of the materials and tools they have, newest there first."""
    return (
        reachable_gear(viewer)
        .filter(owner=owner, visibility=Item.Visibility.PUBLIC, status=Item.Status.ACTIVE)
        .prefetch_related(first_photos())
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
    used = Usage.objects.standing().filter(material=gear).values("creation")
    shown = feed(viewer).filter(pk__in=used).prefetch_related(first_photos())
    return shown.order_by("-published_at")[:most]


def openable_creations(viewer: User) -> QuerySet[Item]:
    """Those, and every published creation of the viewer's own, even a private one: the
    page of a creation is the same for its maker.

    The rules are in the query itself. As a list of keys to be in, PostgreSQL would go through
    all that was ever shared to open a single one."""
    own = Q(owner=viewer, archived_at__isnull=True)
    theirs = standing() & rules.open_to(viewer) & nothing_between(viewer)
    return Item.objects.filter(_PUBLISHED, own | theirs)


def feed(viewer: User) -> QuerySet[Item]:
    """The stream: public creations, newest first."""
    everyones = shared() & Q(visibility=Item.Visibility.PUBLIC)
    return Item.objects.filter(everyones, _PUBLISHED, nothing_between(viewer))


def shown(viewer: User) -> QuerySet[Item]:
    """The same with what's for the viewer and not for everyone: on a maker's page, and from
    whom they follow."""
    return reachable_creations(viewer).filter(rules.shown_to(viewer))


BUSY_DAYS = 7


def tags_in_feed(
    viewer: User, *, begins: str = "", names: Iterable[str] | None = None, most: int = 20
) -> list[dict[str, Any]]:
    """The hashtags the viewer finds in the feed, with how many people use each and on how
    many posts: those that begin with something, those called `names`, or the busy ones of
    these days, not counting what's marked sensitive. By people, not posts: nobody makes a
    hashtag busy alone."""
    items = feed(viewer)
    quiet: set[str] = set()
    if names is not None:
        items = items.filter(tags__name__in=names)
    else:
        quiet = set(QuietTag.objects.values_list("name", flat=True))
        if begins:
            items = items.filter(tags__name__startswith=begins)
        else:
            since = timezone.now() - dt.timedelta(days=BUSY_DAYS)
            items = items.filter(tags__isnull=False, published_at__gte=since, sensitive=False)
    counted = (
        items.order_by()
        .values("tags__name")
        .annotate(people=Count("owner", distinct=True), posts=Count("pk", distinct=True))
        .order_by("-people", "-posts", "tags__name")
    )
    # Left out here: excluded in the query, whatever else is on the same post would go too.
    return [
        {"name": tag["tags__name"], "people": tag["people"], "posts": tag["posts"]}
        for tag in counted[: most + len(quiet)]
        if tag["tags__name"] not in quiet
    ][:most]


def add_followers(tags: list[dict[str, Any]]) -> None:
    """How many follow each: people see it change when they do."""
    names = [tag["name"] for tag in tags]
    counted = TagFollow.objects.filter(name__in=names).values("name").annotate(n=Count("pk"))
    followers = dict(counted.values_list("name", "n"))
    for tag in tags:
        tag["followers"] = followers.get(tag["name"], 0)


def one_tag(viewer: User, name: str) -> dict[str, Any]:
    """The same of one, also when nobody uses it."""
    counted = (
        feed(viewer)
        .filter(tags__name=name)
        .aggregate(people=Count("owner", distinct=True), posts=Count("pk", distinct=True))
    )
    return {"name": name, **counted}


def my_tags(viewer: User, holds: str = "") -> QuerySet[TagFollow, str]:
    """The hashtags they follow, the newest first; only those with `holds` in them."""
    mine = TagFollow.objects.filter(user=viewer).order_by("-pk")
    if holds:
        mine = mine.filter(name__contains=holds)
    return mine.values_list("name", flat=True)


def these_tags(viewer: User, names: Sequence[str]) -> list[dict[str, Any]]:
    """Each of them with its numbers, also those nobody uses."""
    counted = {tag["name"]: tag for tag in tags_in_feed(viewer, names=names, most=len(names))}
    return [counted.get(name, {"name": name, "people": 0, "posts": 0}) for name in names]


def followed_by(viewer: User, *, who: str = "owner", item: str = "pk") -> Q:
    """What's from someone they follow, or has a hashtag they follow. `who` made it and which
    `item` it's about: the names of those fields."""
    # Asked of each post, the newest first, until a page is full: a hashtag can be on thousands.
    # By way of the post's own: the other way around PostgreSQL would first gather all of those.
    on_it = UUIDTaggedItem.objects.filter(object_id=OuterRef(OuterRef(item)))
    tagged = TagFollow.objects.filter(user=viewer, name__in=on_it.values("tag__name"))
    makers = Follow.objects.filter(follower=viewer).values("followed")
    return Q(**{f"{who}__in": makers}) | Q(Exists(tagged))


def _sticker_kinds(viewer: User | None = None) -> Coalesce:
    """The kind of every sticker on it (or only the viewer's), as an array."""
    stuck = Sticker.objects.filter(item=OuterRef("pk"))
    if viewer is not None:
        stuck = stuck.filter(user=viewer)
    kinds = stuck.order_by().values("item").annotate(kinds=ArrayAgg("kind")).values("kinds")
    field = ArrayField(CharField())
    return Coalesce(Subquery(kinds, output_field=field), Value([], output_field=field))


def with_reactions(items: QuerySet[Item], viewer: User) -> QuerySet[Item]:
    return items.annotate(
        like_count=how_many(Like.objects.all(), "item"),
        collect_count=how_many(Collect.objects.all(), "item"),
        liked=Exists(Like.objects.filter(item=OuterRef("pk"), user=viewer)),
        stuck=_sticker_kinds(),
        stuck_by_me=_sticker_kinds(viewer),
        collected=Exists(Collect.objects.filter(item=OuterRef("pk"), user=viewer)),
    )


PHOTOS_IN_LISTS, USES_IN_LISTS = 12, 60


def for_cards(items: QuerySet[Item], viewer: User, *, opened: bool = False) -> QuerySet[Item]:
    """Everything a feed card shows, in a fixed number of queries. All of its photos and all
    it was made with (hundreds, when it was made live) only where it's `opened`."""
    order = ("occurred_at", "pk")
    used: QuerySet[Any] = Usage.objects.standing()
    used = (
        used.order_by(*order) if opened else first_of_each(used, "creation", order, USES_IN_LISTS)
    )
    # django-stubs doesn't know taggit's manager; taggit supports prefetching it.
    cards = items.select_related("owner", "owner__profile", "live_session").prefetch_related(  # type: ignore[misc]
        "photos" if opened else first_photos(most=PHOTOS_IN_LISTS),
        "tags",
        Prefetch(
            "materials_used",
            queryset=used.select_related("material", "part").prefetch_related(
                first_photos("material__photos")
            ),
            to_attr="active_usages",
        ),
    )
    cards = cards.annotate(
        photo_count=how_many(ItemPhoto.objects.all(), "item"),
        comment_count=comments.how_many_on_item(viewer),
        has_sound=Exists(Share.objects.filter(creation=OuterRef("pk"))),
        **comments.follows(viewer),
    )
    return with_reactions(cards, viewer)


HAS_A_PHOTO = Exists(ItemPhoto.objects.filter(item=OuterRef("pk")))

SUGGEST_DAYS = 30
SUGGEST_UNTIL = 3  # follows: after that they find their own way


def suggested_makers(viewer: User, module: str | None = None, most: int = 8) -> list[User]:
    """Makers to follow, for someone who follows (almost) nobody: those who share and go live
    these days, each with how much (`creations`, `lives`). Nobody they blocked, or who blocked
    them, or with a creation taken down."""
    if Follow.objects.filter(follower=viewer).count() >= SUGGEST_UNTIL:
        return []
    since = timezone.now() - dt.timedelta(days=SUGGEST_DAYS)
    shown = feed(viewer).filter(sensitive=False, published_at__gte=since)
    if module:
        shown = shown.filter(module=module)
    busiest = (
        shown.filter(owner__profile__handle__isnull=False)
        .exclude(owner=viewer)
        .exclude(owner__in=Follow.objects.filter(follower=viewer).values("followed"))
        .exclude(owner__in=Item.objects.filter(taken_down_at__isnull=False).values("owner"))
        .order_by()
        .values("owner")
        .annotate(
            creations=Count("pk"),
            lives=Count("pk", filter=Q(live_session__finished=True)),
            to_see=Count("pk", filter=HAS_A_PHOTO),
        )
        .filter(to_see__gt=0)
        .order_by("-lives", "-creations", "owner")
    )
    found = list(busiest[:most])
    people = User.objects.select_related("profile").in_bulk([one["owner"] for one in found])
    makers = []
    for one in found:
        maker: Any = people[one["owner"]]
        maker.creations, maker.lives = one["creations"], one["lives"]
        makers.append(maker)
    return makers


def taste_of(
    makers: Sequence[User], viewer: User, each: int = 2
) -> dict[uuid.UUID, list[ItemPhoto]]:
    """The covers of each maker's newest creations."""
    newest = Window(RowNumber(), partition_by=F("owner"), order_by=F("published_at").desc())
    items = (
        feed(viewer)
        .filter(HAS_A_PHOTO, owner__in=makers, sensitive=False)
        .annotate(place=newest)
        .filter(place__lte=each)
        .order_by("place")
        .prefetch_related(first_photos())
    )
    taste: dict[uuid.UUID, list[ItemPhoto]] = defaultdict(list)
    for item in items:
        taste[item.owner_id].extend(item.photos.all())
    return taste


THINGS_SHOWN = 12


def things_shown(
    cards: Iterable[tuple[Any, uuid.UUID, Sequence[str]]], viewer: User
) -> dict[Any, tuple[list[Item], int]]:
    """For cards about what's new in drawers, each with whose it is and the ids of the things:
    the first few the viewer may see, those with a photo before others, and how many there
    are. Someone can show hundreds at once."""
    cards = list(cards)
    gear = reachable_gear(viewer).filter(
        pk__in={pk for *_, ids in cards for pk in ids}, visibility=Item.Visibility.PUBLIC
    )
    here = {
        str(pk): (owner, seen)
        for pk, owner, seen in gear.order_by()
        .annotate(seen=HAS_A_PHOTO)
        .values_list("pk", "owner", "seen")
    }
    chosen: dict[Any, tuple[list[str], int]] = {}
    for card, owner, ids in cards:
        theirs = [pk for pk in dict.fromkeys(ids) if pk in here and here[pk][0] == owner]
        theirs.sort(key=lambda pk: not here[pk][1])
        chosen[card] = theirs[:THINGS_SHOWN], len(theirs)
    items = Item.objects.prefetch_related(first_photos()).in_bulk(
        [pk for few, _ in chosen.values() for pk in few]
    )
    return {
        card: ([items[uuid.UUID(pk)] for pk in few], all_of_them)
        for card, (few, all_of_them) in chosen.items()
    }
