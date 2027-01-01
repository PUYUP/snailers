from typing import cast

from django.db.models import QuerySet
from django.utils.translation import get_language
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.request import Request
from rest_framework.response import Response

from apps.core.api.pagination import CursorPagination
from apps.modules.clients import client_app, hobby_of
from apps.modules.filters import MODULE_PARAMETER
from apps.modules.registry import Module
from apps.notifications import services, writing
from apps.notifications.api.v1.serializers import (
    ChooseWritingReminderSerializer,
    DeviceSerializer,
    DeviceTokenSerializer,
    MarkReadSerializer,
    NotificationSerializer,
    NotificationSettingsSerializer,
    UnreadCountSerializer,
    WritingReminderSerializer,
)
from apps.notifications.models import Notification
from apps.users import places
from apps.users.models import User


def _me(request: Request) -> User:
    return cast(User, request.user)


def _module(request: Request) -> str | None:
    value = request.query_params.get("module") or None
    if value is not None and value not in Module.values:
        raise ValidationError({"module": [f"No hobby called {value!r}."]})
    return value


def _about(request: Request) -> str | None:
    value = request.query_params.get("about") or None
    if value is not None and value not in services.ABOUT:
        raise ValidationError({"about": [f"Nothing is about {value!r}."]})
    return value


@extend_schema(tags=["notifications"])
@extend_schema_view(
    list=extend_schema(
        summary="My notifications, newest first: this app's inbox (its hobby's and general"
        " ones; X-Snailog-App), one hobby's (?module=), or all",
        parameters=[
            MODULE_PARAMETER,
            OpenApiParameter("unread", bool, description="Only unread ones."),
            OpenApiParameter(
                "about",
                str,
                enum=services.ABOUT,
                description="Only those about people being live, what they published, what"
                " others said, what they did with mine, or new followers.",
            ),
        ],
    ),
)
class NotificationViewSet(mixins.ListModelMixin, viewsets.GenericViewSet[Notification]):
    queryset = Notification.objects.none()  # for schema generation; see get_queryset
    serializer_class = NotificationSerializer
    pagination_class = CursorPagination
    filter_backends = ()

    def get_queryset(self) -> QuerySet[Notification]:
        notifications = services.inbox(
            _me(self.request),
            _module(self.request),
            app=client_app(self.request),
            about=_about(self.request),
        )
        if self.request.query_params.get("unread") in ("true", "1"):
            notifications = notifications.filter(read_at__isnull=True)
        return notifications

    @extend_schema(
        summary="How many are unread, in all and per hobby", responses=UnreadCountSerializer
    )
    @action(detail=False, methods=["get"], url_path="unread-count", pagination_class=None)
    def unread_count(self, request: Request) -> Response:
        total, per_module = services.unread_counts(_me(request), app=client_app(request))
        modules = [{"module": m, "count": n} for m, n in sorted(per_module.items())]
        return Response(UnreadCountSerializer({"count": total, "modules": modules}).data)

    @extend_schema(
        summary="Mark read: these (ids), one hobby's (module), or all",
        request=MarkReadSerializer,
        responses={204: None},
    )
    @action(detail=False, methods=["post"], url_path="read", pagination_class=None)
    def mark_read(self, request: Request) -> Response:
        serializer = MarkReadSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        ids = serializer.validated_data.get("ids")
        services.mark_read(
            _me(request),
            ids=[str(i) for i in ids] if ids is not None else None,
            module=serializer.validated_data.get("module"),
            app=client_app(request),
            until=serializer.validated_data.get("occurred_at"),
        )
        return Response(status=status.HTTP_204_NO_CONTENT)

    @extend_schema(
        summary="Receive push notifications on this phone (FCM token)",
        request=DeviceSerializer,
        responses={204: None},
    )
    @action(detail=False, methods=["post"], pagination_class=None)
    def devices(self, request: Request) -> Response:
        serializer = DeviceSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        said = dict(serializer.validated_data)
        me, zone = _me(request), said.pop("zone", "")
        services.register_device(me, **said, app=client_app(request))
        writing.moved(me, hobby_of(request), zone=zone, utc_offset=said.get("utc_offset"))
        places.are_here(me, zone=zone, language=get_language() or "en")
        return Response(status=status.HTTP_204_NO_CONTENT)

    @extend_schema(
        methods=["GET"],
        summary="What may ring my phones",
        responses=NotificationSettingsSerializer,
    )
    @extend_schema(
        methods=["PATCH"],
        summary="Change what may ring my phones",
        request=NotificationSettingsSerializer(partial=True),
        responses=NotificationSettingsSerializer,
    )
    @action(detail=False, methods=["get", "patch"], url_path="settings", pagination_class=None)
    def what_rings(self, request: Request) -> Response:
        mine = services.settings_of(_me(request))
        if request.method == "PATCH":
            serializer = NotificationSettingsSerializer(mine, data=request.data, partial=True)
            serializer.is_valid(raise_exception=True)
            mine = serializer.save()
        return Response(NotificationSettingsSerializer(mine).data)

    @extend_schema(
        methods=["GET"],
        summary="When this app tells me it's time to write",
        responses=WritingReminderSerializer,
    )
    @extend_schema(
        methods=["PUT"],
        summary="Choose when this app tells me it's time to write",
        request=ChooseWritingReminderSerializer,
        responses=WritingReminderSerializer,
    )
    @action(detail=False, methods=["get", "put"], url_path="writing", pagination_class=None)
    def writing(self, request: Request) -> Response:
        me, hobby = _me(request), hobby_of(request)
        if request.method == "PUT":
            serializer = ChooseWritingReminderSerializer(data=request.data)
            serializer.is_valid(raise_exception=True)
            mine = writing.choose(me, hobby, **serializer.validated_data)
        else:
            mine = writing.reminder_of(me, hobby)
        return Response(WritingReminderSerializer(mine).data)

    @extend_schema(
        summary="Stop push notifications on this phone (on sign-out)",
        request=DeviceTokenSerializer,
        responses={204: None},
    )
    @action(
        detail=False,
        methods=["post"],
        url_path="devices/unregister",
        pagination_class=None,
    )
    def unregister_device(self, request: Request) -> Response:
        serializer = DeviceTokenSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.unregister_device(_me(request), serializer.validated_data["token"])
        return Response(status=status.HTTP_204_NO_CONTENT)
