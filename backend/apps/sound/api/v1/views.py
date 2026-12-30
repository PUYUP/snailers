"""Sound REST API v1: a second phone that listens, and how what it heard gets to the first
(docs/sound.md)."""

import uuid
from typing import cast

from django.shortcuts import get_object_or_404
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.exceptions import ValidationError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.media import signed_url
from apps.feed.queries import openable_creations
from apps.sound import handovers, room, shares
from apps.sound.api.v1.serializers import (
    HandoverAddressSerializer,
    HandoverKeptSerializer,
    HandoverSerializer,
    HandoversSerializer,
    HandoverStartSerializer,
    HeardWithSerializer,
    RoomNowSerializer,
    ShareAddressSerializer,
    ShareKeptSerializer,
    ShareSerializer,
    SharesSerializer,
    ShareStartSerializer,
)
from apps.sound.models import Handover, Share
from apps.users.models import User

A_PAGE = 20  # each has its levels with it


def _me(request: Request) -> User:
    return cast(User, request.user)


@extend_schema(tags=["sound"])
class RoomView(APIView):
    @extend_schema(
        summary="Whether another phone of mine asks this one to listen",
        responses=RoomNowSerializer,
    )
    def get(self, request: Request) -> Response:
        now = room.current(_me(request).pk)
        return Response(RoomNowSerializer({"rooms": [now] if now else []}).data)


@extend_schema(tags=["sound"])
class HandoversView(APIView):
    @extend_schema(
        operation_id="sound_handovers_waiting",
        summary="Recordings waiting for this phone",
        parameters=[
            OpenApiParameter("rooms", str, required=True, description="Up to 50, with commas.")
        ],
        responses=HandoversSerializer,
    )
    def get(self, request: Request) -> Response:
        try:
            rooms = [uuid.UUID(one) for one in request.query_params.get("rooms", "").split(",")]
        except ValueError as error:
            raise ValidationError({"rooms": ["Not ids."]}) from error
        found = Handover.objects.filter(owner=_me(request), room__in=rooms[:50], taken_at=None)
        some = list(found[: A_PAGE + 1])
        answer = {"handovers": some[:A_PAGE], "more": len(some) > A_PAGE}
        return Response(HandoversSerializer(answer, context={"request": request}).data)

    @extend_schema(
        summary="Where to put a recording for my other phone",
        request=HandoverStartSerializer,
        responses={201: HandoverAddressSerializer},
    )
    def post(self, request: Request) -> Response:
        sent = HandoverStartSerializer(data=request.data)
        sent.is_valid(raise_exception=True)
        put = handovers.start(
            _me(request), sent.validated_data["id"], sent.validated_data["size"], request
        )
        return Response(HandoverAddressSerializer(put).data, status.HTTP_201_CREATED)


@extend_schema(tags=["sound"])
class HandoverKeptView(APIView):
    @extend_schema(
        summary="The recording is there", request=HandoverKeptSerializer, responses={204: None}
    )
    def post(self, request: Request) -> Response:
        sent = HandoverKeptSerializer(data=request.data)
        sent.is_valid(raise_exception=True)
        handovers.claim(_me(request), **sent.validated_data)
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["sound"])
class HandoverView(APIView):
    @extend_schema(
        summary="Whether my other phone has it by now",
        description="404: it waited too long, or was never sent.",
        responses=HandoverSerializer,
    )
    def get(self, request: Request, pk: uuid.UUID) -> Response:
        one = get_object_or_404(Handover, owner=_me(request), pk=pk)
        return Response(HandoverSerializer(one, context={"request": request}).data)

    @extend_schema(summary="This phone has it now", responses={204: None})
    def delete(self, request: Request, pk: uuid.UUID) -> Response:
        handovers.taken(_me(request), pk)
        return Response(status=status.HTTP_204_NO_CONTENT)


SHARES_A_PAGE = 200


@extend_schema(tags=["sound"])
class SharesView(APIView):
    @extend_schema(
        operation_id="sound_shares_mine",
        summary="What others hear of mine, and of how many more they can this month",
        parameters=[OpenApiParameter("after", int, description="The `next` of the last answer.")],
        responses=SharesSerializer,
    )
    def get(self, request: Request) -> Response:
        me = _me(request)
        mine = Share.objects.filter(owner=me).select_related("creation")
        if after := request.query_params.get("after"):
            if not after.isdecimal():
                raise ValidationError({"after": ["Not a number."]})
            mine = mine.filter(pk__lt=int(after))
        some = list(mine[: SHARES_A_PAGE + 1])
        month = shares.allowance(me)
        answer = {
            "limit": month.limit,
            "used": month.used,
            "renews_at": month.renews_at,
            "counted": [] if month.limit is None else shares.counted(me),
            "shares": some[:SHARES_A_PAGE],
            "next": some[SHARES_A_PAGE - 1].pk if len(some) > SHARES_A_PAGE else None,
        }
        return Response(SharesSerializer(answer).data)

    @extend_schema(
        summary="Where to put excerpts for others to hear",
        request=ShareStartSerializer,
        responses={201: ShareAddressSerializer},
    )
    def post(self, request: Request) -> Response:
        sent = ShareStartSerializer(data=request.data)
        sent.is_valid(raise_exception=True)
        put = shares.start(_me(request), sent.validated_data["size"], request)
        return Response(ShareAddressSerializer(put).data, status.HTTP_201_CREATED)


@extend_schema(tags=["sound"])
class ShareKeptView(APIView):
    @extend_schema(
        summary="Let others hear them, in place of what they heard before",
        description=(
            "402 when this month's creations are used up. 404 while others can't see anything "
            "yet that it belongs to: try again later, with the same token."
        ),
        request=ShareKeptSerializer,
        responses=ShareSerializer,
    )
    def post(self, request: Request) -> Response:
        sent = ShareKeptSerializer(data=request.data)
        sent.is_valid(raise_exception=True)
        return Response(ShareSerializer(shares.excerpts(_me(request), **sent.validated_data)).data)


@extend_schema(tags=["sound"])
class ShareView(APIView):
    @extend_schema(summary="Only I hear it again", responses={204: None})
    def delete(self, request: Request, kind: str, about: str) -> Response:
        shares.take_back(_me(request), kind, about)
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["sound"])
class HeardView(APIView):
    @extend_schema(
        summary="What there is to be heard with a creation",
        description="As far as its maker shares it. Nobody hears it while it's being made live.",
        responses=HeardWithSerializer,
    )
    def get(self, request: Request, creation: uuid.UUID) -> Response:
        item = get_object_or_404(openable_creations(_me(request)), pk=creation)
        sounds = [
            {
                "page": one["page"],
                "heard": one["share"].heard,
                "ms": one["share"].ms,
                "levels": one["share"].levels,
                "parts": [
                    {
                        **part,
                        "url": signed_url(one["share"].file, request),
                        "file": one["share"].file.name.rpartition("/")[2],
                    }
                    for part in one["share"].parts
                ],
            }
            for one in shares.with_creation(item)
        ]
        return Response(HeardWithSerializer({"sounds": sounds}).data)
