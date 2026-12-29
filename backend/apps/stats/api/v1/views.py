"""Stats REST API v1: what my hobby adds up to."""

import datetime as dt
from typing import cast

from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.modules.filters import MODULE_PARAMETER, module_of
from apps.stats import book, queries
from apps.stats.api.v1.serializers import (
    BookCreationSerializer,
    BookQuerySerializer,
    StatsQuerySerializer,
    StatsSerializer,
)
from apps.users.models import User


class StatsView(APIView):
    @extend_schema(
        tags=["stats"],
        summary="Time, money, creations and favourites over a period (default: all time)",
        parameters=[MODULE_PARAMETER, StatsQuerySerializer],
        responses=StatsSerializer,
    )
    def get(self, request: Request) -> Response:
        query = StatsQuerySerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        asked = query.validated_data
        data = queries.stats(
            cast(User, request.user),
            module_of(request),
            asked.get("start"),
            asked.get("end"),
            dt.timezone(dt.timedelta(minutes=asked["utc_offset"])),
        )
        return Response(StatsSerializer(data, context={"request": request}).data)


class BookView(APIView):
    @extend_schema(
        tags=["stats"],
        summary="What a journal book is made of: my creations finished in these days",
        parameters=[MODULE_PARAMETER, BookQuerySerializer],
        responses=BookCreationSerializer(many=True),
    )
    def get(self, request: Request) -> Response:
        query = BookQuerySerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        asked = query.validated_data
        found = book.creations(
            cast(User, request.user),
            module_of(request),
            asked["start"],
            asked["end"],
            dt.timezone(dt.timedelta(minutes=asked["utc_offset"])),
        )
        if limit := asked.get("limit"):
            found = found[asked["offset"] : asked["offset"] + limit]
        context = {"request": request}
        return Response(BookCreationSerializer(found, many=True, context=context).data)
