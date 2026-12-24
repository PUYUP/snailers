from drf_spectacular.utils import extend_schema
from rest_framework import viewsets
from rest_framework.request import Request
from rest_framework.response import Response

from apps.modules import services
from apps.modules.api.v1.serializers import ModuleSerializer


@extend_schema(tags=["modules"])
class ModuleViewSet(viewsets.ViewSet):
    @extend_schema(summary="The hobbies and which are open", responses=ModuleSerializer(many=True))
    def list(self, request: Request) -> Response:
        rows = [
            {"slug": module.slug, "name": module.name, "status": module.status}
            for module in services.all_modules()
        ]
        return Response(ModuleSerializer(rows, many=True).data)
