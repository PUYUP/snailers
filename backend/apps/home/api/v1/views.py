"""Home REST API v1: everything the app's home page shows, in one request."""

from typing import Any, cast

from django.db.models import Count, Q, QuerySet
from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.collection.queries import first_photos
from apps.core.media import signed_url
from apps.feed import queries as feed
from apps.home.api.v1.serializers import HomeSerializer
from apps.live import queries as live
from apps.live.models import LiveSession
from apps.modules.filters import MODULE_PARAMETER, by_module, module_of
from apps.stats import queries as stats
from apps.users.models import User

PHOTOS = 3
LIVE, SHOWN = 20, 5  # sessions looked at for the card, and on it

# What each part holds, as its page opens on.
PARTS = {
    "materials": Q(kind=Item.Kind.CONSUMABLE, status=Item.Status.ACTIVE),
    "tools": Q(kind=Item.Kind.DURABLE, status=Item.Status.ACTIVE),
    "creations": Q(kind=Item.Kind.CREATION, published_at__isnull=False),
}


class HomeView(APIView):
    @extend_schema(
        tags=["home"],
        summary="A peek into each part of the app: counts and newest photos",
        parameters=[MODULE_PARAMETER],
        responses=HomeSerializer,
    )
    def get(self, request: Request) -> Response:
        me = cast(User, request.user)
        mine = by_module(Item.objects.filter(owner=me, archived_at__isnull=True), request)
        counts = mine.aggregate(**{name: Count("pk", filter=part) for name, part in PARTS.items()})
        shown = by_module(feed.feed(me).filter(sensitive=False), request)
        now = by_module(
            live.visible(me).filter(
                creation__visibility=Item.Visibility.PUBLIC, ended_at__isnull=True
            ),
            request,
            "creation__module",
        )
        data: dict[str, Any] = {
            name: {
                "count": counts[name],
                "photos": self._covers(mine.filter(part).order_by("-created_at")),
            }
            for name, part in PARTS.items()
        }
        data["feed_photos"] = self._covers(shown.order_by("-published_at"))
        data["live"] = now.count()
        on = live.for_cards(now.filter(creation__sensitive=False))
        # Mine first, then the ones with something to see, then the newest.
        data["live_now"] = sorted(
            on.order_by("-started_at")[:LIVE],
            key=lambda s: (s.owner_id != me.pk, not any(u.image for u in s.updates.all())),
        )[:SHOWN]
        again = None if data["live_now"] else live.replay(me, module_of(request))
        data["replay"] = [again] if again else []
        data["been_live"] = by_module(
            LiveSession.objects.filter(owner=me), request, "creation__module"
        ).exists()
        data["stats"] = stats.summary(me, module_of(request))
        return Response(HomeSerializer(data, context={"request": request}).data)

    def _covers(self, items: QuerySet[Item]) -> list[str | None]:
        """Covers of the first few that have a photo."""
        few = items.filter(feed.HAS_A_PHOTO).prefetch_related(first_photos())[:PHOTOS]
        covers = [item.photos.all()[0] for item in few]
        return [
            signed_url(cover.thumbnail or cover.image, self.request, named=True) for cover in covers
        ]
