"""Who sees which activities, and what a card needs."""

import datetime as dt
import uuid
from collections.abc import Iterable
from typing import Any, NamedTuple

from django.db.models import DateTimeField, ExpressionWrapper, F, Prefetch, Q, QuerySet, Subquery
from django.db.models.functions import Coalesce

from apps.activity.models import Activity
from apps.collection.models import Item
from apps.feed import near
from apps.feed import queries as feed
from apps.feed.models import Block, Hide
from apps.live.queries import last_photos
from apps.people import rules
from apps.users.models import User


def stream(viewer: User) -> QuerySet[Activity]:
    """Activities about items the viewer may see, public or for them too: not archived or
    taken down, not by someone they blocked or who blocked them, not on items they hid or
    reported. A creation only counts once it's published, except while it's being made live;
    materials and tools (new in a drawer) never are."""
    unfinished_ok = Q(type=Activity.Type.SHOWED) | Q(
        type=Activity.Type.WENT_LIVE, live_session__ended_at__isnull=True
    )
    return (
        Activity.objects.filter(
            rules.shown_to(viewer, item="item", owner="actor"),
            item__archived_at__isnull=True,
            item__taken_down_at__isnull=True,
            actor__is_active=True,
        )
        .filter(unfinished_ok | Q(item__published_at__isnull=False))
        .exclude(actor__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(actor__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .exclude(item__in=Hide.objects.filter(user=viewer).values("item"))
    )


# So many are put in order together, for one page after the other.
AT_ONCE = 100
_LONG_AGO = dt.datetime(1970, 1, 1, tzinfo=dt.UTC)


class Ranked(NamedTuple):
    near_at: dt.datetime  # when it counts as from, for who looks
    pk: uuid.UUID
    actor: uuid.UUID


def for_you(
    activities: QuerySet[Activity], viewer: User, before: tuple[dt.datetime, uuid.UUID] | None
) -> list[Ranked]:
    """The next ones for this viewer after `before`, what's near them before the rest (`near`):
    as many as are put in order together, and one more if there is any."""
    many, old_enough = AT_ONCE + 1, activities
    if before:
        activities = activities.filter(occurred_at__lte=before[0])
        # After `before` whoever they're from: what's near counts as newer, never as older.
        old_enough = activities.filter(occurred_at__lt=before[0] - near.NEAR)
    # The newest of them, as many as are needed: what counts as from before the last of those
    # isn't among the ones to come, and nothing counts as newer than it is by more than NEAR.
    # So it isn't worked out for all there ever was.
    moments = old_enough.order_by("-occurred_at").values("occurred_at")
    last = Coalesce(Subquery(moments[many - 1 : many]), _LONG_AGO)
    counts_as = F("occurred_at") + near.ahead(viewer, who="actor", item="item")
    ranked = (
        activities.prefetch_related(None)
        .annotate(near_at=ExpressionWrapper(counts_as, output_field=DateTimeField()))
        .filter(occurred_at__gte=last - near.NEAR)
    )
    if before:
        ranked = ranked.filter(Q(near_at__lt=before[0]) | Q(near_at=before[0], pk__lt=before[1]))
    rows = ranked.order_by("-near_at", "-pk").values_list("near_at", "pk", "actor")
    return [Ranked(*row) for row in rows[:many]]


IN_A_ROW = 2


def apart(
    ranked: Iterable[Ranked], who: uuid.UUID | None = None, row: int = 0
) -> tuple[list[Ranked], uuid.UUID | None, int]:
    """No more than two in a row of one person, while there's something of somebody else; and
    whose the last ones are, how many in a row. `who` and `row`: the same of what came before."""
    left, spread = list(ranked), []
    while left:
        other = (at for at, one in enumerate(left) if row < IN_A_ROW or one.actor != who)
        one = left.pop(next(other, 0))
        who, row = one.actor, row + 1 if one.actor == who else 1
        spread.append(one)
    return spread, who, row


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
