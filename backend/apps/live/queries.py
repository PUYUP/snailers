"""Which live sessions a person may see."""

import datetime as dt
import uuid
from typing import Any

from django.core.cache import cache
from django.db.models import Count, Exists, F, OuterRef, Prefetch, Q, QuerySet, Subquery
from django.db.models.functions import Coalesce
from django.utils import timezone

from apps.collection.models import Item, Usage
from apps.collection.queries import first_of_each, first_photos
from apps.feed import near
from apps.feed.models import Block, Hide, Like, Sticker
from apps.live.models import LiveReminder, LiveSession, LiveUpdate, PlannedLive
from apps.people import rules
from apps.users.models import User


def _seen_by(viewer: User) -> Q:
    return (
        Q(
            Q(ended_at__isnull=True) | Q(creation__published_at__isnull=False),
            creation__archived_at__isnull=True,
            creation__taken_down_at__isnull=True,
            owner__is_active=True,
        )
        & ~Q(creation__in=Hide.objects.filter(user=viewer).values("item"))
        & ~Q(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        & ~Q(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
    )


def visible(viewer: User) -> QuerySet[LiveSession]:
    """Sessions of shared, live-able creations, minus people blocked either way and what
    they hid or reported. One that was called off is a draft again, and its maker's alone
    from that moment on."""
    return LiveSession.objects.filter(_seen_by(viewer))


def on_now(viewer: User) -> QuerySet[LiveSession]:
    """Everyone's that is for everyone or for them too, and their own whoever it's for: most
    are private, and that's the way back to it."""
    shown = rules.shown_to(viewer, item="creation") | Q(owner=viewer)
    return visible(viewer).filter(shown, ended_at__isnull=True)


def nearest_first(sessions: QuerySet[LiveSession], viewer: User) -> QuerySet[LiveSession]:
    """Those from around them (`near`) before the others, however long they're on already."""
    ahead = near.ahead(viewer, who="owner", item="creation")
    return sessions.order_by(ahead.desc(), "-started_at", "-pk")


PHOTOS_ON_CARDS = 5


def last_photos(of: str = "updates", most: int = PHOTOS_ON_CARDS) -> Prefetch[Any, Any, Any]:
    """To prefetch only the latest photos of a timeline, the newest first: one can have
    hundreds of them."""
    photos = LiveUpdate.objects.exclude(image="")
    return Prefetch(of, first_of_each(photos, "session", ("-created_at", "-id"), most))


def _with_materials(sessions: QuerySet[LiveSession]) -> QuerySet[LiveSession]:
    used = Usage.objects.select_related("material", "part", "reversal")
    return sessions.select_related("owner", "owner__profile", "creation").prefetch_related(
        Prefetch(
            "creation__materials_used",
            queryset=used.prefetch_related(first_photos("material__photos")),
        )
    )


def for_cards(sessions: QuerySet[LiveSession]) -> QuerySet[LiveSession]:
    """Everything a card shows, in a fixed number of queries."""
    return _with_materials(sessions).prefetch_related(last_photos())


def for_timeline(sessions: QuerySet[LiveSession]) -> QuerySet[LiveSession]:
    """The same with every moment of it."""
    return _with_materials(sessions).prefetch_related("updates", "creation__photos")


def reachable(viewer: User) -> QuerySet[LiveSession]:
    """By id: what they may see (`rules.open_to`), or the viewer's own (even private)."""
    shared = _seen_by(viewer) & rules.open_to(viewer, item="creation")
    return LiveSession.objects.filter(Q(owner=viewer) | shared)


# A maker may be late; after this the plan is off.
LATE = dt.timedelta(hours=1)


def planned(viewer: User) -> QuerySet[PlannedLive]:
    """What's coming up, soonest first: everyone's but of people blocked either way."""
    return (
        PlannedLive.objects.filter(
            session__isnull=True, starts_at__gt=timezone.now() - LATE, owner__is_active=True
        )
        .exclude(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .select_related("owner", "owner__profile")
        .annotate(
            waiting=Count("reminders"),
            reminded=Exists(LiveReminder.objects.filter(plan=OuterRef("pk"), user=viewer)),
        )
        .order_by("starts_at", "pk")
    )


# To be worth watching again a session needs this many photos.
REPLAY_PHOTOS = 3
# Later than this it's no news any more that somebody was live.
MISSED_FOR = dt.timedelta(hours=4)
_CHOICES, _KNOWN = 5, 60
_KNOWN_FOR = 5 * 60  # seconds


def _finished() -> QuerySet[LiveSession]:
    """Those that only just ended, the best first, by what people did with them."""

    def total(model: type[Like] | type[Sticker]) -> Coalesce:
        each = model.objects.filter(item=OuterRef("creation")).order_by().values("item")
        return Coalesce(Subquery(each.annotate(n=Count("pk")).values("n")), 0)

    moments = LiveUpdate.objects.filter(session=OuterRef("pk")).exclude(image="").order_by()
    return (
        LiveSession.objects.filter(
            finished=True,
            ended_at__gte=timezone.now() - MISSED_FOR,
            creation__visibility=Item.Visibility.PUBLIC,
            creation__sensitive=False,
        )
        .annotate(
            shots=Subquery(moments.values("session").annotate(n=Count("pk")).values("n")),
            liked=total(Like) + total(Sticker),
        )
        .filter(shots__gte=REPLAY_PHOTOS)
        .order_by(F("liked").desc(), "-ended_at")
    )


def _best(module: str | None) -> list[uuid.UUID]:
    """The best of everyone's. The same for all who look, and a lot to count: so not again for
    each time that someone opens the app."""

    def look() -> list[uuid.UUID]:
        sessions = _finished()
        if module:
            sessions = sessions.filter(creation__module=module)
        return list(sessions.values_list("pk", flat=True)[:_KNOWN])

    return cache.get_or_set(f"live:best:{module or ''}", look, _KNOWN_FOR) or []


def missed(viewer: User, module: str | None = None) -> list[LiveSession]:
    """Other people's that ended in the last hours, the best first, to still see them come
    together. Which of them they watched only their phone knows."""
    known = _best(module)
    seen = visible(viewer).filter(
        pk__in=known,
        ended_at__gte=timezone.now() - MISSED_FOR,
        creation__visibility=Item.Visibility.PUBLIC,
        creation__sensitive=False,
    )
    others = seen.exclude(owner=viewer).select_related("owner", "owner__profile", "creation")
    found = others.in_bulk()
    return [found[pk] for pk in known if pk in found][:_CHOICES]
