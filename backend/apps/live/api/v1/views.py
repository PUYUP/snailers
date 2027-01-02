"""Live REST API v1: people making something right now, and the timelines of it."""

from datetime import timedelta
from typing import Any, cast

from django.db.models import F, QuerySet
from django.utils import timezone
from django.utils.translation import gettext as _
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import PermissionDenied
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.collection.queries import first_photos
from apps.core.api.pagination import PlainListPagination
from apps.feed.api.v1.serializers import ReportSerializer
from apps.feed.api.v1.views import send_report, taken_back
from apps.feed.models import Follow
from apps.live import plans, queries, realtime, services, shown, videos
from apps.live.api.v1.serializers import (
    ChangeSerializer,
    EndLiveSerializer,
    FinishSerializer,
    LiveCoverSerializer,
    LiveSessionDetailSerializer,
    LiveSessionSerializer,
    LiveStickerSerializer,
    LiveVideoSerializer,
    PlannedLiveSerializer,
    StartSerializer,
    UpdateSerializer,
    VideoAllowanceSerializer,
)
from apps.live.models import LiveSession, LiveVideo, PlannedLive
from apps.modules.filters import MODULE_PARAMETER, by_module
from apps.users.models import User

RECENT = timedelta(hours=24)


class LiveStickerThrottle(UserRateThrottle):
    """Tapping away is the fun of it; a script isn't."""

    scope = "live_stickers"


class LiveVideoThrottle(UserRateThrottle):
    """Making one keeps a worker busy for a while; asking whether it's ready doesn't."""

    scope = "live_videos"

    def allow_request(self, request: Request, view: APIView) -> bool:
        return request.method != "POST" or super().allow_request(request, view)


def _me(request: Request) -> User:
    return cast(User, request.user)


STATE = OpenApiParameter(
    "state",
    str,
    enum=["now", "recent"],
    description="now (default): still live, also my own private one. "
    "recent: ended in the last 24 hours.",
)


@extend_schema(tags=["live"])
@extend_schema_view(
    list=extend_schema(
        summary="Who is making something now (or recently)", parameters=[STATE, MODULE_PARAMETER]
    ),
    retrieve=extend_schema(summary="A session and its timeline (poll it while live)"),
)
class LiveViewSet(
    mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet[LiveSession]
):
    queryset = LiveSession.objects.none()  # for schema generation; see get_queryset
    pagination_class = PlainListPagination
    filter_backends = ()

    def get_serializer_class(self) -> type:
        return (
            LiveSessionSerializer
            if self.action in ("list", "mine")
            else LiveSessionDetailSerializer
        )

    def get_queryset(self) -> QuerySet[LiveSession]:
        me = _me(self.request)
        if self.action == "list":
            if self.request.query_params.get("state") == "recent":
                shown = queries.visible(me).filter(creation__visibility=Item.Visibility.PUBLIC)
            else:
                shown = queries.on_now(me)
            listed = self._in_state(by_module(shown, self.request, "creation__module"))
            return queries.for_cards(listed)
        # By id: public or unlisted, or my own (even private).
        reachable = queries.reachable(me)
        return reachable.select_related("owner", "creation")

    def _in_state(self, sessions: QuerySet[LiveSession]) -> QuerySet[LiveSession]:
        if self.request.query_params.get("state") == "recent":
            recent = sessions.filter(ended_at__gte=timezone.now() - RECENT)
            return recent.order_by("-ended_at", "-pk")
        return queries.nearest_first(sessions.filter(ended_at__isnull=True), _me(self.request))

    def _mine(self, pk: str) -> LiveSession:
        session = self.get_object()
        if session.owner_id != _me(self.request).pk:
            raise PermissionDenied(_("Only the maker can change this session."))
        return session

    def _detail(self, session: LiveSession, code: int = status.HTTP_200_OK) -> Response:
        fresh = queries.for_timeline(LiveSession.objects.all()).get(pk=session.pk)
        return Response(
            LiveSessionDetailSerializer(fresh, context=self.get_serializer_context()).data, code
        )

    def retrieve(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        session, me = self.get_object(), _me(request)
        if session.owner_id == me.pk:
            return self._detail(session)

        def make() -> dict[str, Any]:
            return dict(self._detail(session).data)

        return Response(
            {
                **shown.to_others(session.pk, request.get_host(), make),
                "watching": realtime.watchers(session.pk) if session.is_live else 0,
                "is_following": Follow.objects.filter(
                    follower=me, followed=session.owner_id
                ).exists(),
            }
        )

    @extend_schema(
        summary="My sessions, live first; or with `state` only those",
        parameters=[STATE],
        responses=LiveSessionSerializer(many=True),
    )
    @action(detail=False, methods=["get"])
    def mine(self, request: Request) -> Response:
        sessions = LiveSession.objects.filter(owner=_me(request))
        if request.query_params.get("state"):
            sessions = self._in_state(sessions)
        else:
            live_first = F("ended_at").desc(nulls_first=True)
            sessions = sessions.order_by(live_first, "-started_at", "-pk")
        page = self.paginate_queryset(queries.for_cards(sessions))
        return Response(
            LiveSessionSerializer(page, many=True, context=self.get_serializer_context()).data
        )

    @extend_schema(
        summary="Start: a draft creation and a live session for it",
        request=StartSerializer,
        responses={201: LiveSessionDetailSerializer},
    )
    def create(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        serializer = StartSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        session = services.start(_me(request), **serializer.validated_data)
        return self._detail(session, status.HTTP_201_CREATED)

    @extend_schema(
        summary="Change what I'm doing now, or its name, who sees it, and how it looks",
        request=ChangeSerializer,
        responses=LiveSessionDetailSerializer,
    )
    def partial_update(self, request: Request, pk: str) -> Response:
        serializer = ChangeSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.change(self._mine(pk), **serializer.validated_data)
        return self._detail(self._mine(pk))

    @extend_schema(
        summary="Add a timeline photo and/or note",
        request=UpdateSerializer,
        responses={201: LiveSessionDetailSerializer},
    )
    @action(detail=True, methods=["post"])
    def updates(self, request: Request, pk: str) -> Response:
        serializer = UpdateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        session = self._mine(pk)
        services.add_update(session, **serializer.validated_data)
        return self._detail(session, status.HTTP_201_CREATED)

    @extend_schema(
        summary="Finish: publish the creation",
        description="For whoever `visibility` says; a private one is in its maker's own book only.",
        request=FinishSerializer,
        responses=LiveSessionDetailSerializer,
    )
    @action(detail=True, methods=["post"])
    def finish(self, request: Request, pk: str) -> Response:
        ended = FinishSerializer(data=request.data)
        ended.is_valid(raise_exception=True)
        session = services.finish(self._mine(pk), _me(request), **ended.validated_data)
        return self._detail(session)

    @extend_schema(
        summary="Another picture out of a video of it as the cover of what was made",
        description="Only once it's published. The video is shown by that picture too.",
        request=LiveCoverSerializer,
        responses=LiveSessionDetailSerializer,
    )
    @action(detail=True, methods=["post"])
    def cover(self, request: Request, pk: str) -> Response:
        chosen = LiveCoverSerializer(data=request.data)
        chosen.is_valid(raise_exception=True)
        return self._detail(services.cover(self._mine(pk), **chosen.validated_data))

    @extend_schema(
        summary="Take back a timeline photo or note (e.g. a photo taken automatically)",
        request=None,
        responses={204: None},
    )
    @action(
        detail=True,
        methods=["delete"],
        url_path=r"updates/(?P<update_id>[0-9a-f-]{36})",
        url_name="remove-update",
    )
    def remove_update(self, request: Request, pk: str, update_id: str) -> Response:
        session = self._mine(pk)
        services.remove_update(session, update_id)
        return taken_back()

    @extend_schema(
        summary="Send a sticker over the stage, seen by everyone watching",
        request=LiveStickerSerializer,
        responses={204: None},
    )
    @action(detail=True, methods=["post"], throttle_classes=[LiveStickerThrottle])
    def stickers(self, request: Request, pk: str) -> Response:
        serializer = LiveStickerSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.stick(self.get_object(), _me(request), serializer.validated_data["sticker"])
        return Response(status=status.HTTP_204_NO_CONTENT)

    @extend_schema(
        summary="Report it to moderators (also hides it for me)",
        request=ReportSerializer,
        responses={204: None},
    )
    @action(detail=True, methods=["post"])
    def report(self, request: Request, pk: str) -> Response:
        return send_report(request, self.get_object().creation, self)

    @extend_schema(
        methods=["GET"],
        summary="My short video of a finished session (poll it while it is being made)",
        responses=LiveVideoSerializer,
    )
    @extend_schema(
        methods=["POST"],
        summary="Make a short, upright video of a finished session's photos",
        description="402 once this month's videos are used up (see `live/videos/`).",
        request=None,
        responses=LiveVideoSerializer,
    )
    @action(detail=True, methods=["get", "post"], throttle_classes=[LiveVideoThrottle])
    def video(self, request: Request, pk: str) -> Response:
        session = self._mine(pk)
        video = (
            videos.ask(session)
            if request.method == "POST"
            else videos.current(session) or LiveVideo(state="none")
        )
        return Response(LiveVideoSerializer(video, context=self.get_serializer_context()).data)

    @extend_schema(
        summary="My videos of this month, and how many it can be",
        responses=VideoAllowanceSerializer,
    )
    @action(detail=False, methods=["get"])
    def videos(self, request: Request) -> Response:
        mine = videos.allowance(_me(request))
        sessions = LiveSession.objects.filter(
            pk__in=[use.session_id for use in mine.made]
        ).prefetch_related(first_photos("creation__photos"))
        covers = {s.pk: next(iter(s.creation.photos.all()), None) for s in sessions}
        context = {**self.get_serializer_context(), "covers": covers}
        return Response(VideoAllowanceSerializer(mine, context=context).data)

    @extend_schema(
        summary="Cancel: end without publishing (the creation stays a draft)",
        request=EndLiveSerializer,
        responses=LiveSessionDetailSerializer,
    )
    @action(detail=True, methods=["post"])
    def cancel(self, request: Request, pk: str) -> Response:
        ended = EndLiveSerializer(data=request.data)
        ended.is_valid(raise_exception=True)
        return self._detail(services.cancel(self._mine(pk), **ended.validated_data))


@extend_schema(tags=["live"])
@extend_schema_view(
    list=extend_schema(
        summary="Live sessions coming up, soonest first", parameters=[MODULE_PARAMETER]
    ),
    destroy=extend_schema(summary="Call mine off"),
)
class PlannedLiveViewSet(
    mixins.ListModelMixin, mixins.DestroyModelMixin, viewsets.GenericViewSet[PlannedLive]
):
    queryset = PlannedLive.objects.none()  # for schema generation; see get_queryset
    serializer_class = PlannedLiveSerializer
    pagination_class = PlainListPagination
    filter_backends = ()

    def get_queryset(self) -> QuerySet[PlannedLive]:
        planned = queries.planned(_me(self.request))
        return by_module(planned, self.request) if self.action == "list" else planned

    def _one(self, pk: Any, code: int = status.HTTP_200_OK) -> Response:
        fresh = queries.planned(_me(self.request)).get(pk=pk)
        return Response(self.get_serializer(fresh).data, code)

    @extend_schema(
        summary="Say when I'll go live: my followers hear it",
        responses={201: PlannedLiveSerializer},
    )
    def create(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        planned = plans.plan(_me(request), **serializer.validated_data)
        return self._one(planned.pk, status.HTTP_201_CREATED)

    def perform_destroy(self, instance: PlannedLive) -> None:
        if instance.owner_id != _me(self.request).pk:
            raise PermissionDenied(_("Only the maker can call this off."))
        plans.call_off(instance)

    @extend_schema(
        summary="Remind me when it starts (POST), or don't (DELETE)",
        request=None,
        responses=PlannedLiveSerializer,
    )
    @action(detail=True, methods=["post", "delete"])
    def remind(self, request: Request, pk: str) -> Response:
        plans.remind(_me(request), self.get_object(), on=request.method == "POST")
        return taken_back() if request.method == "DELETE" else self._one(pk)
