"""People REST API v1: finding them, and choosing who something is for."""

import uuid
from typing import Any, cast

from django.db.models import QuerySet
from django.shortcuts import get_object_or_404
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, status, viewsets
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.core.api.pagination import PlainListPagination
from apps.feed.api.v1.views import taken_back
from apps.people import queries, services
from apps.people.api.v1.serializers import (
    FEW,
    PAGE,
    ChooseSerializer,
    CircleSerializer,
    DoorSerializer,
    GuestsSerializer,
    PersonSerializer,
    SaveCircleSerializer,
)
from apps.people.models import Circle, Guest
from apps.users.models import User


def _me(request: Request) -> User:
    return cast(User, request.user)


class FindThrottle(UserRateThrottle):
    """Typing a name asks a few times; going through all names is something else."""

    scope = "find_people"


class AskThrottle(UserRateThrottle):
    """Each rings somebody's phone. Looking whether the door is open doesn't."""

    scope = "asks"

    def allow_request(self, request: Request, view: APIView) -> bool:
        return request.method != "POST" or super().allow_request(request, view)


class PeopleView(APIView):
    throttle_classes = [FindThrottle]
    pagination_class = PlainListPagination

    @extend_schema(
        tags=["people"],
        operation_id="people_list",
        summary="People by name or username; without words those I know",
        description="Who never showed anything to everyone is found by their whole username "
        "only, unless one of us follows the other.",
        parameters=[
            OpenApiParameter("q", str, description="A part of their name or username."),
            OpenApiParameter("limit", int),
            OpenApiParameter("offset", int),
        ],
        responses=PersonSerializer(many=True),
    )
    def get(self, request: Request) -> Response:
        found = queries.find(_me(request), request.query_params.get("q", "")[:80])
        people = PlainListPagination().paginate_queryset(found, request)
        return Response(PersonSerializer(people, many=True, context={"request": request}).data)


@extend_schema(tags=["people"])
class GuestsView(APIView):
    def _mine(self, request: Request, item: uuid.UUID) -> Item:
        mine = Item.objects.filter(owner=_me(request), kind__in=Item.MADE)
        return get_object_or_404(mine.select_related("owner"), pk=item)

    def _answer(self, request: Request, item: Item, words: str = "", start: int = 0) -> Response:
        asking, let_in = (
            queries.guests(item, Guest.State.ASKED),
            queries.guests(item, Guest.State.IN),
        )
        found = queries.guests(item, Guest.State.IN, words) if words else let_in
        both = {
            "asking": [guest.person for guest in asking[:PAGE]],
            "asking_count": asking.count(),
            "let_in": [guest.person for guest in found[start : start + PAGE]],
            "let_in_count": let_in.count(),
        }
        return Response(GuestsSerializer(both, context={"request": request}).data)

    @extend_schema(
        summary="Who may see something of mine that's for chosen people, and who asks to",
        parameters=[
            OpenApiParameter("q", str, description="Of who's let in: a part of their name."),
            OpenApiParameter("offset", int, description="Of who's let in."),
        ],
        responses=GuestsSerializer,
    )
    def get(self, request: Request, item: uuid.UUID) -> Response:
        start = request.query_params.get("offset", "")
        return self._answer(
            request,
            self._mine(request, item),
            request.query_params.get("q", "")[:80],
            min(int(start), services.MOST_GUESTS) if start.isdecimal() else 0,
        )

    @extend_schema(
        summary="Choose people for it, let in who asks or don't",
        request=ChooseSerializer,
        responses=GuestsSerializer,
    )
    def patch(self, request: Request, item: uuid.UUID) -> Response:
        chosen = ChooseSerializer(data=request.data)
        chosen.is_valid(raise_exception=True)
        mine = self._mine(request, item)
        services.choose(mine, **chosen.validated_data)
        return self._answer(request, mine)


@extend_schema(tags=["people"])
class DoorView(APIView):
    throttle_classes = [AskThrottle]

    def _answer(self, request: Request, door: services.Door) -> Response:
        return Response(DoorSerializer(door, context={"request": request}).data)

    @extend_schema(
        summary="Where a link leads who may not see what's behind it (yet)",
        description="`pk`: of a creation, or of the live session it's made in.",
        responses=DoorSerializer,
    )
    def get(self, request: Request, pk: uuid.UUID) -> Response:
        return self._answer(request, services.door(_me(request), pk))

    @extend_schema(
        summary="Ask to come in (POST), or don't any more (DELETE)",
        request=None,
        responses=DoorSerializer,
    )
    def post(self, request: Request, pk: uuid.UUID) -> Response:
        return self._answer(request, services.ask(_me(request), pk))

    @extend_schema(summary="Don't ask any more", request=None, responses={204: None})
    def delete(self, request: Request, pk: uuid.UUID) -> Response:
        services.ask_no_more(_me(request), pk)
        return taken_back()


@extend_schema(tags=["people"])
@extend_schema_view(
    list=extend_schema(summary="My groups of people, by name"),
    retrieve=extend_schema(summary="One of them, with everyone in it"),
    destroy=extend_schema(summary="Forget it; nobody loses what they may see"),
)
class CircleViewSet(
    mixins.ListModelMixin,
    mixins.RetrieveModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet[Circle],
):
    queryset = Circle.objects.none()  # for schema generation; see get_queryset
    serializer_class = CircleSerializer
    pagination_class = None
    filter_backends = ()

    def get_queryset(self) -> QuerySet[Circle]:
        return queries.circles(_me(self.request))

    def list(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        mine = list(self.get_queryset())  # at most `services.MOST_CIRCLES`
        firsts = queries.first_in_circles(mine, _me(request), FEW)
        context = {**self.get_serializer_context(), "firsts": firsts}
        return Response(CircleSerializer(mine, many=True, context=context).data)

    def _save(self, request: Request, circle: Circle | None) -> Circle:
        asked = SaveCircleSerializer(data=request.data, context={"new": circle is None})
        asked.is_valid(raise_exception=True)
        return services.save_circle(_me(request), circle, **asked.validated_data)

    @extend_schema(
        summary="A new group", request=SaveCircleSerializer, responses={201: CircleSerializer}
    )
    def create(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        return Response(
            self.get_serializer(self._save(request, None)).data, status.HTTP_201_CREATED
        )

    @extend_schema(
        summary="Another name, or other people in it",
        request=SaveCircleSerializer,
        responses=CircleSerializer,
    )
    def partial_update(self, request: Request, pk: str) -> Response:
        return Response(self.get_serializer(self._save(request, self.get_object())).data)
