from typing import Any, cast

from django.http import Http404
from drf_spectacular.utils import extend_schema
from rest_framework import viewsets
from rest_framework.request import Request
from rest_framework.response import Response

from apps.modules import registry, services
from apps.modules.api.v1.serializers import ModuleSerializer, ModuleUpdateSerializer
from apps.modules.registry import ModuleInfo
from apps.users.models import User


def _row(module: ModuleInfo, hidden: bool) -> dict[str, Any]:
    return {"slug": module.slug, "name": module.name, "status": module.status, "hidden": hidden}


@extend_schema(tags=["modules"])
class ModuleViewSet(viewsets.ViewSet):
    lookup_field = "slug"
    lookup_value_regex = "[a-z_]+"

    @extend_schema(
        summary="The hobbies, in home-screen order, with the ones I hid",
        responses=ModuleSerializer(many=True),
    )
    def list(self, request: Request) -> Response:
        user = cast(User, request.user)
        rows = [_row(module, hidden) for module, hidden in services.for_user(user)]
        return Response(ModuleSerializer(rows, many=True).data)

    @extend_schema(
        summary="Hide a hobby from home, or show it again",
        request=ModuleUpdateSerializer,
        responses=ModuleSerializer,
    )
    def partial_update(self, request: Request, slug: str) -> Response:
        module = registry.get(slug)
        if module is None:
            raise Http404
        serializer = ModuleUpdateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        hidden = serializer.validated_data["hidden"]
        services.set_hidden(cast(User, request.user), module, hidden=hidden)
        return Response(ModuleSerializer(_row(module, hidden)).data)
