"""Feed REST API v1: the public stream of creations and what people do with it."""

from collections.abc import Iterable
from typing import Any, cast

from django.db.models import Exists, OuterRef, Q, QuerySet, Subquery
from django.shortcuts import get_object_or_404
from django.utils.translation import gettext as _
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import NotFound, Throttled
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from apps.collection import services as collection
from apps.collection.models import Item
from apps.collection.queries import how_many, times_used
from apps.comments.models import Comment
from apps.core.api.pagination import CursorPagination, PlainListPagination
from apps.core.tags import normalize_tag
from apps.feed import challenges, queries, services
from apps.feed.api.v1.serializers import (
    AuthorProfileSerializer,
    AuthorSerializer,
    ChallengeSerializer,
    DrawerItemDetailSerializer,
    DrawerItemSerializer,
    FeedItemSerializer,
    FeedTagSerializer,
    ReactionsSerializer,
    ReportSerializer,
    SentReportSerializer,
    SuggestedAuthorSerializer,
)
from apps.feed.filters import SHOW_PARAMETER, items_that_show
from apps.feed.models import Block, Collect, Follow, Hide, Like, Report, Sticker, TagFollow
from apps.journal import made
from apps.journal.models import Made
from apps.live import plans
from apps.live.models import LiveBell
from apps.modules.filters import MODULE_PARAMETER, by_module, module_of
from apps.users.models import User


def _me(request: Request) -> User:
    return cast(User, request.user)


def taken_back() -> Response:
    """How v1 answers a DELETE: the apps out there take nothing else for a success."""
    return Response(status=status.HTTP_204_NO_CONTENT)


class ReportThrottle(UserRateThrottle):
    """A moderator hears of each."""

    scope = "reports"


def send_report(request: Request, target: Item | Made | Comment | User, view: APIView) -> Response:
    limit = ReportThrottle()
    if not limit.allow_request(request, view):
        raise Throttled(limit.wait())
    serializer = ReportSerializer(data=request.data)
    serializer.is_valid(raise_exception=True)
    services.report(
        _me(request),
        target,
        **serializer.validated_data,
        site=request.build_absolute_uri("/").rstrip("/"),
    )
    return Response(status=status.HTTP_204_NO_CONTENT)


class FeedPagination(CursorPagination):
    ordering = "-published_at"


class ReportPagination(CursorPagination):
    ordering = "-created_at"


class DrawerPagination(CursorPagination):
    ordering = ("-shown_at", "-id")  # type: ignore[assignment]  # many shown at once


class CollectedPagination(CursorPagination):
    ordering = "-collected_at"


@extend_schema(tags=["feed"])
@extend_schema_view(
    list=extend_schema(
        summary="The feed: public creations from everyone, newest first",
        parameters=[
            OpenApiParameter("author", str, description="Only this maker's (@handle)."),
            OpenApiParameter("tag", str, description="Only with this hashtag."),
            OpenApiParameter(
                "following", bool, description="Only from people and hashtags I follow."
            ),
            MODULE_PARAMETER,
            SHOW_PARAMETER,
        ],
    ),
    retrieve=extend_schema(summary="One shared creation, as a feed card"),
)
class FeedViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet[Item]):
    queryset = Item.objects.none()  # for schema generation; see get_queryset
    serializer_class = FeedItemSerializer
    pagination_class = FeedPagination
    filter_backends = ()  # filters below are explicit query params

    def get_queryset(self) -> QuerySet[Item]:
        me = _me(self.request)
        if self.action == "list":
            asked = self.request.query_params
            following = asked.get("following") in ("true", "1")
            # From someone in particular also what isn't for everyone, but for me.
            there = queries.shown(me) if following or asked.get("author") else queries.feed(me)
            items = by_module(there, self.request).filter(items_that_show(self.request))
            if handle := asked.get("author"):
                items = items.filter(owner__profile__handle=handle.lstrip("@").lower())
            if tag := self.request.query_params.get("tag"):
                items = items.filter(tags__name=normalize_tag(tag))
            if following:
                items = items.filter(queries.followed_by(me))
        elif self.action == "retrieve":
            items = queries.openable_creations(me)
        else:  # to do something with; a card opened from a link or a profile may be unlisted
            return queries.reachable_creations(me).select_related("owner")
        return queries.for_cards(items, me, opened=self.action == "retrieve")

    @extend_schema(
        summary="Creations I collected, most recent first",
        parameters=[SHOW_PARAMETER],
        responses=FeedItemSerializer(many=True),
    )
    @action(detail=False, methods=["get"], pagination_class=CollectedPagination)
    def collected(self, request: Request) -> Response:
        me = _me(request)
        mine = Collect.objects.filter(user=me, item=OuterRef("pk"))
        items = queries.for_cards(
            queries.reachable_creations(me)
            .filter(items_that_show(request), collects__user=me)
            .annotate(collected_at=Subquery(mine.values("created_at")[:1])),
            me,
        )
        page = self.paginate_queryset(items)
        return self.get_paginated_response(
            FeedItemSerializer(page, many=True, context=self.get_serializer_context()).data
        )

    def _reactions(self, pk: str) -> Response:
        if self.request.method == "DELETE":
            return taken_back()
        item = queries.with_reactions(Item.objects.filter(pk=pk), _me(self.request)).get()
        return Response(ReactionsSerializer(item).data)

    def _toggle(self, request: Request, pk: str, model: type[Like] | type[Collect]) -> Response:
        item = self.get_object()  # 404 unless reachable
        services.react(_me(request), item, model, on=request.method == "POST")
        return self._reactions(pk)

    @extend_schema(
        summary="Like (POST) or unlike (DELETE)", request=None, responses=ReactionsSerializer
    )
    @action(detail=True, methods=["post", "delete"])
    def like(self, request: Request, pk: str) -> Response:
        return self._toggle(request, pk, Like)

    @extend_schema(
        summary="Collect into my saved creations (POST) or remove (DELETE)",
        request=None,
        responses=ReactionsSerializer,
    )
    @action(detail=True, methods=["post", "delete"])
    def collect(self, request: Request, pk: str) -> Response:
        return self._toggle(request, pk, Collect)

    @extend_schema(
        summary="Stick a sticker on (POST) or peel it off (DELETE)",
        request=None,
        parameters=[
            OpenApiParameter("sticker", str, OpenApiParameter.PATH, enum=[*Sticker.Kind.values])
        ],
        responses=ReactionsSerializer,
    )
    @action(detail=True, methods=["post", "delete"], url_path=r"stickers/(?P<sticker>[a-z_]+)")
    def stickers(self, request: Request, pk: str, sticker: str) -> Response:
        if sticker not in Sticker.Kind.values:
            raise NotFound(_("No such sticker."))
        services.stick(_me(request), self.get_object(), sticker, on=request.method == "POST")
        return self._reactions(pk)

    @extend_schema(summary="Don't show me this again", request=None, responses={204: None})
    @action(detail=True, methods=["post"])
    def hide(self, request: Request, pk: str) -> Response:
        Hide.objects.get_or_create(user=_me(request), item=self.get_object())
        return Response(status=status.HTTP_204_NO_CONTENT)

    @extend_schema(
        summary="Report to moderators (also hides it for me)",
        request=ReportSerializer,
        responses={204: None},
    )
    @action(detail=True, methods=["post"])
    def report(self, request: Request, pk: str) -> Response:
        return send_report(request, self.get_object(), self)


@extend_schema(tags=["feed"])
@extend_schema_view(
    list=extend_schema(
        summary="A maker's drawer: the materials and tools they show, newest there first",
        parameters=[
            OpenApiParameter("author", str, required=True, description="Whose (@handle)."),
            OpenApiParameter("tag", str, description="Only with this hashtag."),
        ],
        responses=DrawerItemSerializer(many=True),
    ),
    retrieve=extend_schema(
        summary="One of them, and the creations it's seen on",
        responses=DrawerItemDetailSerializer,
    ),
)
class DrawerViewSet(
    mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet[Item]
):
    queryset = Item.objects.none()  # for schema generation; see get_queryset
    serializer_class = DrawerItemSerializer
    pagination_class = DrawerPagination
    filter_backends = ()

    def get_queryset(self) -> QuerySet[Item]:
        me, params = _me(self.request), self.request.query_params
        if self.action == "list":
            handle = params.get("author", "").lstrip("@").lower()
            owner = get_object_or_404(User, is_active=True, profile__handle=handle)
            items = queries.drawer(me, owner)
            if tag := params.get("tag"):
                items = items.filter(tags__name=normalize_tag(tag))
            return items
        return (
            queries.reachable_gear(me)
            .select_related("owner", "owner__profile")
            .prefetch_related("photos", "tags")  # type: ignore[misc]
            .annotate(
                times_used=times_used(),
                wished=Exists(
                    Item.objects.filter(
                        owner=me, wished_from=OuterRef("pk"), archived_at__isnull=True
                    )
                ),
            )
        )

    def get_serializer_class(self) -> type:
        return DrawerItemSerializer if self.action == "list" else DrawerItemDetailSerializer

    @extend_schema(
        summary="Put it on my wishlist (POST) or take it off (DELETE)",
        request=None,
        responses=DrawerItemDetailSerializer,
    )
    @action(detail=True, methods=["post", "delete"])
    def wish(self, request: Request, pk: str) -> Response:
        me, item = _me(request), self.get_object()
        if request.method == "DELETE":
            collection.unwish(me, item)
            return taken_back()
        collection.wish_for(me, item)
        return Response(self.get_serializer(self.get_object()).data)

    @extend_schema(
        summary="Report to moderators (also hides it for me)",
        request=ReportSerializer,
        responses={204: None},
    )
    @action(detail=True, methods=["post"])
    def report(self, request: Request, pk: str) -> Response:
        return send_report(request, self.get_object(), self)


@extend_schema(tags=["feed"])
@extend_schema_view(retrieve=extend_schema(summary="A maker's public profile"))
class AuthorViewSet(mixins.RetrieveModelMixin, viewsets.GenericViewSet[User]):
    queryset = User.objects.none()  # for schema generation; see get_queryset
    serializer_class = AuthorProfileSerializer
    lookup_field = "profile__handle"
    lookup_url_kwarg = "handle"
    lookup_value_regex = "[^/]+"  # a handle can have dots
    pagination_class = None

    def get_queryset(self) -> QuerySet[User]:
        me = _me(self.request)
        shown = queries.shown(me)
        return (
            User.objects.filter(is_active=True, profile__handle__isnull=False)
            .exclude(pk__in=Block.objects.filter(blocked=me).values("blocker"))
            .select_related("profile")
            .annotate(
                creations=how_many(shown.filter(kind=Item.Kind.CREATION), "owner"),
                pages=how_many(shown.filter(kind=Item.Kind.PAGE), "owner"),
                made=how_many(made.open_to(me), "owner"),
                follower_count=how_many(Follow.objects.all(), "followed"),
                following_count=how_many(Follow.objects.all(), "follower"),
                is_following=Exists(Follow.objects.filter(follower=me, followed=OuterRef("pk"))),
                live_bell=Exists(LiveBell.objects.filter(user=me, maker=OuterRef("pk"))),
            )
        )

    def get_object(self) -> User:
        handle = self.kwargs["handle"].lstrip("@").lower()
        return get_object_or_404(self.get_queryset(), profile__handle=handle)

    @extend_schema(summary="Block (POST) or unblock (DELETE)", request=None, responses={204: None})
    @action(detail=True, methods=["post", "delete"])
    def block(self, request: Request, handle: str) -> Response:
        me = _me(request)
        target = get_object_or_404(
            User, profile__handle=handle.lstrip("@").lower()
        )  # also reachable once blocked, to unblock
        if request.method == "POST":
            services.block(me, target)
        else:
            services.unblock(me, target)
        return Response(status=status.HTTP_204_NO_CONTENT)

    @extend_schema(
        summary="Report this person to moderators",
        request=ReportSerializer,
        responses={204: None},
    )
    @action(detail=True, methods=["post"])
    def report(self, request: Request, handle: str) -> Response:
        return send_report(request, self.get_object(), self)

    @extend_schema(
        summary="Follow (POST) or unfollow (DELETE): hear when they publish or go live",
        request=None,
        responses=AuthorProfileSerializer,
    )
    @action(detail=True, methods=["post", "delete"])
    def follow(self, request: Request, handle: str) -> Response:
        me, target = _me(request), self.get_object()
        if request.method == "DELETE":
            services.unfollow(me, target)
            return taken_back()
        services.follow(me, target)
        return Response(
            AuthorProfileSerializer(self.get_object(), context=self.get_serializer_context()).data
        )

    @extend_schema(
        summary="Remind me whenever they go live (POST), or don't (DELETE): for who doesn't"
        " follow them",
        request=None,
        responses=AuthorProfileSerializer,
    )
    @action(detail=True, methods=["post", "delete"])
    def bell(self, request: Request, handle: str) -> Response:
        plans.ring(_me(request), self.get_object(), on=request.method == "POST")
        if request.method == "DELETE":
            return taken_back()
        return Response(
            AuthorProfileSerializer(self.get_object(), context=self.get_serializer_context()).data
        )

    @extend_schema(
        summary="People I blocked, the last one first",
        parameters=[OpenApiParameter("q", str, description="Only whose name or handle has this.")],
        responses=AuthorSerializer(many=True),
    )
    @action(detail=False, methods=["get"], pagination_class=PlainListPagination)
    def blocked(self, request: Request) -> Response:
        mine: QuerySet[Any] = Block.objects.filter(blocker=_me(request))
        if q := request.query_params.get("q", "").strip().removeprefix("@"):
            mine = mine.filter(
                Q(blocked__profile__handle__icontains=q) | Q(blocked__name__icontains=q)
            )
        mine = mine.select_related("blocked__profile").order_by("-created_at", "-pk")
        users = [one.blocked for one in self.paginate_queryset(mine) or []]
        return Response(AuthorSerializer(users, many=True, context={"request": request}).data)

    @extend_schema(
        summary="Makers to follow, for who follows fewer than three",
        parameters=[MODULE_PARAMETER],
        responses=SuggestedAuthorSerializer(many=True),
    )
    @action(detail=False, methods=["get"])
    def suggested(self, request: Request) -> Response:
        me = _me(request)
        makers = queries.suggested_makers(me, module_of(request))
        context = {"request": request, "taste": queries.taste_of(makers, me)}
        return Response(SuggestedAuthorSerializer(makers, many=True, context=context).data)


TAG_NAME = OpenApiParameter("name", str, OpenApiParameter.PATH, description="With or without #.")


@extend_schema(tags=["feed"])
@extend_schema_view(
    retrieve=extend_schema(summary="A hashtag: how many use it", parameters=[TAG_NAME])
)
class TagViewSet(viewsets.GenericViewSet[Item]):
    queryset = Item.objects.none()  # for schema generation: these are counted, not kept
    serializer_class = FeedTagSerializer
    lookup_url_kwarg = "name"
    lookup_value_regex = "[^/]+"  # any letter of any language
    pagination_class = PlainListPagination
    filter_backends = ()

    def _answer(
        self, tags: dict[str, Any] | Iterable[dict[str, Any]], *, many: bool = False
    ) -> Response:
        found = [tags] if isinstance(tags, dict) else list(tags)
        queries.add_followers(found)
        mine = TagFollow.objects.filter(
            user=_me(self.request), name__in=[tag["name"] for tag in found]
        )
        followed = set(mine.values_list("name", flat=True))
        context = {"request": self.request, "followed": followed}
        return Response(
            FeedTagSerializer(found if many else found[0], many=many, context=context).data
        )

    @extend_schema(
        summary="The busy hashtags of these days, those that begin with something, or mine",
        parameters=[
            OpenApiParameter(
                "q",
                str,
                description="How it begins; of mine, what's in it. Without it: the busy ones.",
            ),
            OpenApiParameter("mine", bool, description="Those I follow instead, newest first."),
        ],
        responses=FeedTagSerializer(many=True),
    )
    def list(self, request: Request) -> Response:
        me, params = _me(request), request.query_params
        wanted = normalize_tag(params.get("q", ""))
        if params.get("mine") in ("true", "1"):
            names: Any = queries.my_tags(me, holds=wanted)
            names = self.paginate_queryset(names) or []
            return self._answer(queries.these_tags(me, names), many=True)
        return self._answer(queries.tags_in_feed(me, begins=wanted), many=True)

    def retrieve(self, request: Request, name: str) -> Response:
        return self._answer(queries.one_tag(_me(request), normalize_tag(name)))

    @extend_schema(
        summary="Follow a hashtag (POST) or stop (DELETE)",
        request=None,
        parameters=[TAG_NAME],
        responses=FeedTagSerializer,
    )
    @action(detail=True, methods=["post", "delete"])
    def follow(self, request: Request, name: str) -> Response:
        me, name = _me(request), normalize_tag(name)
        if not name or len(name) > 100:
            raise NotFound()
        if request.method == "DELETE":
            services.unfollow_tag(me, name)
            return taken_back()
        services.follow_tag(me, name)
        return self._answer(queries.one_tag(me, name))


@extend_schema(tags=["feed"])
@extend_schema_view(list=extend_schema(summary="What I reported, and what came of it"))
class SentReportViewSet(mixins.ListModelMixin, viewsets.GenericViewSet[Report]):
    queryset = Report.objects.none()  # for schema generation; see get_queryset
    serializer_class = SentReportSerializer
    pagination_class = ReportPagination
    filter_backends = ()

    def get_queryset(self) -> QuerySet[Report]:
        return Report.objects.filter(user=_me(self.request)).select_related(
            "item", "made", "person__profile"
        )


class ChallengeView(APIView):
    @extend_schema(
        summary="The challenge of this week", tags=["feed"], responses=ChallengeSerializer
    )
    def get(self, request: Request) -> Response:
        week = challenges.this_week()
        if week is None:
            raise NotFound()
        return Response(ChallengeSerializer(challenges.shown(week, _me(request))).data)
