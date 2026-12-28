"""Journal REST API v1: my own digital journal, and what others show of theirs
(docs/journal-canvas.md)."""

import uuid
from typing import Any, cast

from django.shortcuts import get_object_or_404
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.exceptions import APIException, NotFound, ValidationError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.feed.queries import openable_creations
from apps.journal import pictures, services, showing
from apps.journal.api.v1.serializers import (
    ChangesSerializer,
    KeepAllSerializer,
    KeptAllSerializer,
    PageKeptSerializer,
    PageSerializer,
    PageWriteSerializer,
    PictureAddressesSerializer,
    PictureFilesSerializer,
    PicturesSerializer,
    PictureTokensSerializer,
    ShownPagesSerializer,
)
from apps.journal.models import KEY_LENGTH
from apps.users.models import User

MAX_BODY = 9 * 1024 * 1024  # a little less than what gets here at all (deploy/Caddyfile)
MOST = 500


class TooLarge(APIException):
    status_code = status.HTTP_413_REQUEST_ENTITY_TOO_LARGE
    default_detail = "Too large."


def _me(request: Request) -> User:
    return cast(User, request.user)


def _read(serializer: Any, request: Request) -> dict[str, Any]:
    if int(request.META.get("CONTENT_LENGTH") or 0) > MAX_BODY:
        raise TooLarge
    filled = serializer(data=request.data)
    filled.is_valid(raise_exception=True)
    return cast(dict[str, Any], filled.validated_data)


@extend_schema(tags=["journal"])
class ChangesView(APIView):
    @extend_schema(
        summary="What changed in my journals",
        parameters=[
            OpenApiParameter("after", int, description="The `revision` of the last answer.")
        ],
        responses=ChangesSerializer,
    )
    def get(self, request: Request) -> Response:
        try:
            after = max(0, int(request.query_params.get("after", 0)))
        except ValueError as error:
            raise ValidationError({"after": ["A whole number."]}) from error
        return Response(
            ChangesSerializer(services.changes(_me(request), after=after, most=MOST)).data
        )

    @extend_schema(
        summary="Keep what I changed",
        description="Books, stickers, washi and the rest; pages have their own address. Those "
        "that changed here in the meantime aren't saved but told as they are now.",
        request=KeepAllSerializer,
        responses=KeptAllSerializer,
    )
    def post(self, request: Request) -> Response:
        asked = _read(KeepAllSerializer, request)["changes"]
        changes = [{"data": None, **change} for change in asked]
        return Response(KeptAllSerializer({"changes": services.keep(_me(request), changes)}).data)


@extend_schema(tags=["journal"])
class PageView(APIView):
    @extend_schema(summary="A page with everything on it", responses=PageSerializer)
    def get(self, request: Request, key: str) -> Response:
        page = services.read_page(_me(request), key)
        if page is None:
            raise NotFound
        return Response(PageSerializer(page).data)

    @extend_schema(
        summary="Keep a page",
        request=PageWriteSerializer,
        responses=PageKeptSerializer,
    )
    def put(self, request: Request, key: str) -> Response:
        if len(key) > KEY_LENGTH:
            raise NotFound
        kept = services.write_page(_me(request), key, **_read(PageWriteSerializer, request))
        return Response(PageKeptSerializer(kept).data)


@extend_schema(tags=["journal"])
class ShownView(APIView):
    @extend_schema(
        summary="What can be done with the pages of a digital journal in the feed",
        description="One for each of its photos, in their order; none if there's nothing.",
        responses=ShownPagesSerializer,
    )
    def get(self, request: Request, pk: uuid.UUID) -> Response:
        items = openable_creations(_me(request)).filter(kind=Item.Kind.PAGE)
        found = showing.pages_of(get_object_or_404(items, pk=pk), request)
        return Response(ShownPagesSerializer({"pages": found}).data)


@extend_schema(tags=["journal"])
class PicturesView(APIView):
    @extend_schema(
        summary="Where to get pictures",
        parameters=[OpenApiParameter("names", str, description="Up to 50, with commas between.")],
        responses=PictureFilesSerializer,
    )
    def get(self, request: Request) -> Response:
        names = [name for name in request.query_params.get("names", "").split(",") if name]
        found = pictures.addresses(_me(request), names[: pictures.AT_ONCE], request)
        return Response(PictureFilesSerializer({"pictures": found}).data)

    @extend_schema(
        summary="Where to put pictures",
        description="They go straight to the storage, and are kept once their tokens are told.",
        request=PicturesSerializer,
        responses={201: PictureAddressesSerializer},
    )
    def post(self, request: Request) -> Response:
        wanted = _read(PicturesSerializer, request)["pictures"]
        put = pictures.start(_me(request), wanted, request)
        return Response(PictureAddressesSerializer({"pictures": put}).data, status.HTTP_201_CREATED)


@extend_schema(tags=["journal"])
class PicturesKeptView(APIView):
    @extend_schema(
        summary="These pictures are there", request=PictureTokensSerializer, responses={204: None}
    )
    def post(self, request: Request) -> Response:
        pictures.claim(_me(request), _read(PictureTokensSerializer, request)["tokens"])
        return Response(status=status.HTTP_204_NO_CONTENT)
