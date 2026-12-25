"""Who sees which creations in the feed, and the data a feed card needs."""

from django.db.models import Count, Exists, IntegerField, OuterRef, Prefetch, Q, QuerySet, Subquery
from django.db.models.functions import Coalesce

from apps.collection.models import Item, Usage
from apps.collection.sharing import shared_items
from apps.feed.models import Block, Collect, Hide, Like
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
            collected=Exists(Collect.objects.filter(item=OuterRef("pk"), user=viewer)),
        )
    )
