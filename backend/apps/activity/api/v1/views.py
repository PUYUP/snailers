from typing import Any, cast

from django.db.models import QuerySet
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, viewsets

from apps.activity import queries
from apps.activity.api.v1.serializers import ActivitySerializer
from apps.activity.models import Activity
from apps.core.api.pagination import CursorPagination
from apps.feed.filters import SHOW_PARAMETER, shown_only
from apps.modules.filters import MODULE_PARAMETER, by_module
from apps.users.models import User


class ActivityPagination(CursorPagination):
    ordering = "-occurred_at"


@extend_schema(tags=["activity"])
@extend_schema_view(
    list=extend_schema(
        summary="The activity stream, newest first: a hobby's feed with ?module=",
        parameters=[
            MODULE_PARAMETER,
            SHOW_PARAMETER,
            OpenApiParameter("author", str, description="Only this person's (@handle)."),
        ],
    ),
)
class ActivityViewSet(mixins.ListModelMixin, viewsets.GenericViewSet[Activity]):
    queryset = Activity.objects.none()  # for schema generation; see get_queryset
    serializer_class = ActivitySerializer
    pagination_class = ActivityPagination
    filter_backends = ()

    def get_queryset(self) -> QuerySet[Activity]:
        me = cast(User, self.request.user)
        activities = by_module(queries.stream(me), self.request)
        if handle := self.request.query_params.get("author"):
            activities = activities.filter(actor__profile__handle=handle.lstrip("@").lower())
        activities = queries.that_show(activities, shown_only(self.request))
        return queries.for_cards(activities, me)

    def paginate_queryset(self, queryset: Any) -> Any:
        page = super().paginate_queryset(queryset)
        self.shown = queries.shown(page or [], cast(User, self.request.user))
        return page

    def get_serializer_context(self) -> dict[str, Any]:
        return {**super().get_serializer_context(), "shown": getattr(self, "shown", {})}
