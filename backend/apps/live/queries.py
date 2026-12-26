"""Which live sessions a person may see."""

import datetime as dt

from django.db.models import Count, Exists, F, OuterRef, Prefetch, Q, QuerySet, Subquery
from django.db.models.functions import Coalesce
from django.utils import timezone

from apps.collection.models import Item, Usage
from apps.feed.models import Block, Hide, Like, Sticker
from apps.live.models import LiveReminder, LiveSession, LiveUpdate, PlannedLive
from apps.users.models import User


def visible(viewer: User) -> QuerySet[LiveSession]:
    """Sessions of shared, live-able creations, minus people blocked either way and what
    they hid or reported."""
    return (
        LiveSession.objects.filter(
            creation__archived_at__isnull=True,
            creation__taken_down_at__isnull=True,
            owner__is_active=True,
        )
        .exclude(creation__in=Hide.objects.filter(user=viewer).values("item"))
        .exclude(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
    )


def for_cards(sessions: QuerySet[LiveSession]) -> QuerySet[LiveSession]:
    """Everything a card (or a whole timeline) shows, in a fixed number of queries."""
    return sessions.select_related("owner", "owner__profile", "creation").prefetch_related(
        "updates",
        "creation__photos",
        Prefetch(
            "creation__materials_used",
            queryset=Usage.objects.select_related("material", "part", "reversal").prefetch_related(
                "material__photos"
            ),
        ),
    )


def reachable(viewer: User) -> QuerySet[LiveSession]:
    """By id: public or unlisted, or the viewer's own (even private)."""
    shared = visible(viewer).exclude(creation__visibility=Item.Visibility.PRIVATE)
    return LiveSession.objects.filter(Q(owner=viewer) | Q(pk__in=shared.values("pk")))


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
REPLAY_DAYS = 60
_CHOICES = 5


def replay(viewer: User, module: str | None = None) -> LiveSession | None:
    """One finished session to watch come together: another each day from the best few, by
    what people did with them. Someone else's, unless there's only the viewer's own."""

    def total(model: type[Like] | type[Sticker]) -> Coalesce:
        each = model.objects.filter(item=OuterRef("creation")).order_by().values("item")
        return Coalesce(Subquery(each.annotate(n=Count("pk")).values("n")), 0)

    moments = LiveUpdate.objects.filter(session=OuterRef("pk")).exclude(image="").order_by()
    sessions = (
        visible(viewer)
        .filter(
            finished=True,
            ended_at__gte=timezone.now() - dt.timedelta(days=REPLAY_DAYS),
            creation__visibility=Item.Visibility.PUBLIC,
            creation__sensitive=False,
        )
        .exclude(creation__in=Hide.objects.filter(user=viewer).values("item"))
        .annotate(
            shots=Subquery(moments.values("session").annotate(n=Count("pk")).values("n")),
            liked=total(Like) + total(Sticker),
        )
        .filter(shots__gte=REPLAY_PHOTOS)
        .order_by(F("liked").desc(), "-ended_at")
        .select_related("owner", "owner__profile", "creation")
    )
    if module:
        sessions = sessions.filter(creation__module=module)
    best = list(sessions.exclude(owner=viewer)[:_CHOICES]) or list(sessions[:_CHOICES])
    return best[timezone.now().toordinal() % len(best)] if best else None
