"""Which live sessions a person may see."""

from django.db.models import Q, QuerySet

from apps.collection.models import Item
from apps.feed.models import Block
from apps.live.models import LiveSession
from apps.users.models import User


def visible(viewer: User) -> QuerySet[LiveSession]:
    """Sessions of shared, live-able creations, minus people blocked either way."""
    return (
        LiveSession.objects.filter(
            creation__archived_at__isnull=True, creation__taken_down_at__isnull=True
        )
        .exclude(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
    )


def reachable(viewer: User) -> QuerySet[LiveSession]:
    """By id: public or unlisted, or the viewer's own (even private)."""
    shared = visible(viewer).exclude(creation__visibility=Item.Visibility.PRIVATE)
    return LiveSession.objects.filter(Q(owner=viewer) | Q(pk__in=shared.values("pk")))
