"""Export REST API v1: everything I keep here, part by part."""

from typing import cast

from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.export import tables
from apps.export.api.v1.serializers import ExportPartSerializer
from apps.users.models import User


class ExportView(APIView):
    @extend_schema(
        tags=["export"],
        summary="Everything I keep here, part by part: rows for spreadsheets, and my photos",
        parameters=[
            OpenApiParameter("after", str, description="`next` of the part before; none at first.")
        ],
        responses=ExportPartSerializer,
    )
    def get(self, request: Request) -> Response:
        me = cast(User, request.user)
        after = request.query_params.get("after", "")
        part = tables.part(me, after)
        shown = {**vars(part), "total": None if after else tables.total(me)}
        return Response(ExportPartSerializer(shown, context={"request": request}).data)
