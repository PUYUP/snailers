"""Who sees which activities, and what a card needs."""

from collections.abc import Iterable
from typing import Any

from django.db.models import Prefetch, Q, QuerySet

from apps.activity.models import Activity
from apps.collection.models import Item
from apps.feed import queries as feed
from apps.feed.models import Block, Hide
from apps.live.queries import last_photos
from apps.users.models import User


def stream(viewer: User) -> QuerySet[Activity]:
    """Activities about public items the viewer may see: not archived or taken down, not
    by someone they blocked or who blocked them, not on items they hid or reported. A
    creation only counts once it's published, except while it's being made live; materials
    and tools (new in a drawer) never are."""
    unfinished_ok = Q(type=Activity.Type.SHOWED) | Q(
        type=Activity.Type.WENT_LIVE, live_session__ended_at__isnull=True
    )
    return (
        Activity.objects.filter(
            item__visibility=Item.Visibility.PUBLIC,
            item__archived_at__isnull=True,
            item__taken_down_at__isnull=True,
            actor__is_active=True,
        )
        .filter(unfinished_ok | Q(item__published_at__isnull=False))
        .exclude(actor__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(actor__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .exclude(item__in=Hide.objects.filter(user=viewer).values("item"))
    )


def that_show(activities: QuerySet[Activity], what: str | None) -> QuerySet[Activity]:
    """Only those about something made live, creations, or pages of digital journals."""
    live = [Activity.Type.WENT_LIVE, Activity.Type.FINISHED_LIVE]
    match what:
        case "live":
            return activities.filter(type__in=live)
        case "creation":
            return activities.filter(
                type=Activity.Type.PUBLISHED,
                item__kind=Item.Kind.CREATION,
            )
        case "made":
            return activities.filter(item__kind=Item.Kind.CREATION)
        case "page":
            return activities.filter(item__kind=Item.Kind.PAGE)
        case _:
            return activities


def for_cards(activities: QuerySet[Activity], viewer: User) -> QuerySet[Activity]:
    """Each activity with its item as a feed card, in a fixed number of queries. What's new
    in drawers comes with `shown`."""
    return activities.select_related("actor", "actor__profile", "live_session").prefetch_related(
        Prefetch("item", queryset=feed.for_cards(Item.objects.all(), viewer)),
        last_photos("live_session__updates", 1),
    )


def shown(activities: Iterable[Activity], viewer: User) -> dict[Any, tuple[list[Item], int]]:
    """For those about what's new in a drawer: the first few things, and how many there are."""
    cards = [
        (one.pk, one.actor_id, one.payload.get("items", []))
        for one in activities
        if one.type == Activity.Type.SHOWED
    ]
    return feed.things_shown(cards, viewer) if cards else {}
