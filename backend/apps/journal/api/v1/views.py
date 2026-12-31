"""Journal REST API v1: my own digital journal, and what others show of theirs
(docs/journal-canvas.md)."""

import uuid
from typing import Any, cast

from django.db.models import F
from django.shortcuts import get_object_or_404
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.exceptions import APIException, NotFound, ValidationError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.core.api.pagination import CursorPagination
from apps.feed.api.v1.serializers import ReportSerializer
from apps.feed.api.v1.views import send_report
from apps.feed.queries import openable_creations
from apps.journal import made, pictures, recordings, services, showing
from apps.journal.api.v1.serializers import (
    ChangesSerializer,
    KeepAllSerializer,
    KeptAllSerializer,
    MadeThingsSerializer,
    PageKeptSerializer,
    PageSerializer,
    PagesSerializer,
    PageWriteSerializer,
    PictureAddressesSerializer,
    PictureFilesSerializer,
    PicturesSerializer,
    PictureTokensSerializer,
    RecordingSerializer,
    RecordingWriteSerializer,
    ShowMadeSerializer,
    ShownMadeThingsSerializer,
    ShownPagesSerializer,
    TakenThingsSerializer,
    TakeSerializer,
    TimesSerializer,
)
from apps.journal.models import KEY_LENGTH, Made, Recording, Taking
from apps.users.models import User

MAX_BODY = 9 * 1024 * 1024  # a little less than what gets here at all (deploy/Caddyfile)
MOST = 500
AT_ONCE = pictures.AT_ONCE  # names in one question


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


def _names(request: Request, name: str) -> list[str]:
    given = request.query_params.get(name, "").split(",")
    return [one for one in given if one][:AT_ONCE]


@extend_schema(tags=["journal"])
class PagesView(APIView):
    @extend_schema(
        operation_id="journal_pages_many",
        summary="Pages with everything on them",
        parameters=[OpenApiParameter("keys", str, description="Up to 50, with commas between.")],
        responses=PagesSerializer,
    )
    def get(self, request: Request) -> Response:
        pages, missing = services.read_pages(_me(request), _names(request, "keys"))
        return Response(PagesSerializer({"pages": pages, "missing": missing}).data)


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


AFTER = OpenApiParameter("after", str, description="The `key` of the last piece that came.")


@extend_schema(tags=["journal"])
class ShownRecordingView(APIView):
    @extend_schema(
        summary="How a page in the feed was made",
        description="`at`: which of its photos, from 0. In pieces; ask for the next while "
        "there's `more`.",
        parameters=[AFTER],
        responses=RecordingSerializer,
    )
    def get(self, request: Request, pk: uuid.UUID, at: int) -> Response:
        items = openable_creations(_me(request)).filter(kind=Item.Kind.PAGE)
        after = request.query_params.get("after", "")
        found = recordings.shown(get_object_or_404(items, pk=pk), at, after=after, request=request)
        if found is None:
            raise NotFound
        return Response(RecordingSerializer(found).data)


@extend_schema(tags=["journal"])
class RecordingView(APIView):
    @extend_schema(
        summary="How a page of mine was made", parameters=[AFTER], responses=RecordingSerializer
    )
    def get(self, request: Request, page: str) -> Response:
        after = request.query_params.get("after", "")
        found = recordings.of_page(_me(request), page, after=after, request=request)
        return Response(RecordingSerializer(found).data)


@extend_schema(tags=["journal"])
class TimesView(APIView):
    @extend_schema(
        summary="How long I was at each piece of my recordings", responses=TimesSerializer
    )
    def get(self, request: Request) -> Response:
        pieces = Recording.objects.filter(owner=_me(request), seconds__gt=0)
        return Response(TimesSerializer({"pieces": pieces.values("key", "seconds")}).data)


@extend_schema(tags=["journal"])
class RecordingPieceView(APIView):
    @extend_schema(
        summary="Keep a piece of how a page was made",
        description="One for each time it was open. A piece never changes under its key.",
        request=RecordingWriteSerializer,
        responses={204: None},
    )
    def put(self, request: Request, page: str, key: str) -> Response:
        if max(len(page), len(key)) > KEY_LENGTH:
            raise NotFound
        sent = _read(RecordingWriteSerializer, request)
        recordings.keep(
            _me(request),
            page,
            key,
            began=sent["began"],
            data=sent["data"],
            names=sent["pictures"],
        )
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["journal"])
class PicturesView(APIView):
    @extend_schema(
        summary="Where to get pictures",
        parameters=[OpenApiParameter("names", str, description="Up to 50, with commas between.")],
        responses=PictureFilesSerializer,
    )
    def get(self, request: Request) -> Response:
        found = pictures.addresses(_me(request), _names(request, "names"), request)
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


class MadePagination(CursorPagination):
    ordering = ("-shown_at", "-id")  # type: ignore[assignment]
    page_size = 30


@extend_schema(tags=["journal"])
class MadeView(APIView):
    @extend_schema(
        summary="What someone made themselves and shows on their profile",
        parameters=[
            OpenApiParameter("handle", str, description="Whose; mine without it."),
            OpenApiParameter("kind", str, enum=Made.Kind.values, description="Only these."),
            OpenApiParameter("cursor", str, description="`next` of the page before."),
            OpenApiParameter("page_size", int, description="At most 100; 30 without it."),
        ],
        responses=MadeThingsSerializer,
    )
    def get(self, request: Request) -> Response:
        owner = me = _me(request)
        if handle := request.query_params.get("handle", "").lstrip("@").lower():
            owner = get_object_or_404(User, is_active=True, profile__handle=handle)
        pages = MadePagination()
        some = pages.paginate_queryset(
            made.of(owner, me, request.query_params.get("kind", "")), request, view=self
        )
        page = {
            "things": made.looks(some or [], request),
            "next": pages.get_next_link(),
            "counts": made.counts(owner, me),
        }
        return Response(MadeThingsSerializer(page, context={"request": request}).data)

    @extend_schema(
        summary="Show something I made, change who may use it, or show it no longer",
        request=ShowMadeSerializer,
        responses={204: None},
    )
    def put(self, request: Request) -> Response:
        sent = _read(ShowMadeSerializer, request)
        if sent["usable"] is None:
            made.hide(_me(request), [sent["key"]])
        else:
            made.show(_me(request), sent["kind"], sent["key"], usable=sent["usable"])
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["journal"])
class MadeThingView(APIView):
    @extend_schema(summary="Show it no longer; who took it keeps it", responses={204: None})
    def delete(self, request: Request, pk: uuid.UUID) -> Response:
        one = get_object_or_404(Made, pk=pk, owner=_me(request))
        made.hide(one.owner, [one.key])
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["journal"])
class ShownMadeView(APIView):
    @extend_schema(
        summary="All of mine that's shown, without how it looks",
        responses=ShownMadeThingsSerializer,
    )
    def get(self, request: Request) -> Response:
        me = _me(request)
        return Response(ShownMadeThingsSerializer({"things": made.of(me, me)}).data)


@extend_schema(tags=["journal"])
class TakeMadeView(APIView):
    @extend_schema(
        summary="Take it to use on my pages", request=TakeSerializer, responses={204: None}
    )
    def post(self, request: Request, pk: uuid.UUID) -> Response:
        me = _me(request)
        key = _read(TakeSerializer, request)["key"]
        made.take(me, get_object_or_404(made.seen_by(me), pk=pk), key)
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["journal"])
class ReportMadeView(APIView):
    @extend_schema(
        summary="Report it to moderators", request=ReportSerializer, responses={204: None}
    )
    def post(self, request: Request, pk: uuid.UUID) -> Response:
        return send_report(request, get_object_or_404(made.seen_by(_me(request)), pk=pk), self)


@extend_schema(tags=["journal"])
class TakenView(APIView):
    @extend_schema(summary="Who made what I took", responses=TakenThingsSerializer)
    def get(self, request: Request) -> Response:
        mine = Taking.objects.filter(user=_me(request), made__owner__profile__handle__isnull=False)
        things = mine.values("key", handle=F("made__owner__profile__handle"))
        return Response(TakenThingsSerializer({"things": things}).data)
