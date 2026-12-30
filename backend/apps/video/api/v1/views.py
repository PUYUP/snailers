"""Video REST API v1: videos of my own journaling, kept in the cloud (docs/video.md)."""

import uuid
from typing import cast

from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.exceptions import ValidationError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.users.models import User
from apps.video import cloud
from apps.video.api.v1.serializers import (
    KeptTakeSerializer,
    VideoAddressSerializer,
    VideoClaimSerializer,
    VideoCloudSerializer,
    VideoStartSerializer,
)
from apps.video.models import KeptVideo

A_PAGE = 500


def _me(request: Request) -> User:
    return cast(User, request.user)


@extend_schema(tags=["video"])
class VideoCloudView(APIView):
    @extend_schema(
        operation_id="video_cloud_mine",
        summary="Videos of mine that are in the cloud, in the pieces they were recorded in",
        parameters=[
            OpenApiParameter("after", uuid.UUID, description="The `next` of the last answer.")
        ],
        responses=VideoCloudSerializer,
    )
    def get(self, request: Request) -> Response:
        me = _me(request)
        mine = KeptVideo.objects.filter(owner=me).order_by("pk")
        if after := request.query_params.get("after"):
            try:
                mine = mine.filter(pk__gt=uuid.UUID(after))
            except ValueError as error:
                raise ValidationError({"after": ["Not an id."]}) from error
        some = list(mine[: A_PAGE + 1])
        answer = {
            "used_ms": cloud.used_ms(me),
            "most_ms": cloud.MOST_MS,
            "pieces": some[:A_PAGE],
            "next": some[A_PAGE - 1].pk if len(some) > A_PAGE else None,
        }
        return Response(VideoCloudSerializer(answer).data)

    @extend_schema(
        summary="Where to put a piece of a video to keep it",
        description="402 without PRO + Recording; 409 when there's no more room.",
        request=VideoStartSerializer,
        responses={201: VideoAddressSerializer},
    )
    def post(self, request: Request) -> Response:
        sent = VideoStartSerializer(data=request.data)
        sent.is_valid(raise_exception=True)
        given = sent.validated_data
        put = cloud.start(_me(request), given["id"], given["size"], given["ms"], request)
        return Response(VideoAddressSerializer(put).data, status.HTTP_201_CREATED)


@extend_schema(tags=["video"])
class VideoCloudClaimView(APIView):
    @extend_schema(
        summary="The piece is there", request=VideoClaimSerializer, responses={204: None}
    )
    def post(self, request: Request) -> Response:
        sent = VideoClaimSerializer(data=request.data)
        sent.is_valid(raise_exception=True)
        cloud.claim(_me(request), **sent.validated_data)
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["video"])
class VideoCloudTakeView(APIView):
    @extend_schema(
        summary="One video of mine: to watch it, or to have it on this phone",
        responses=KeptTakeSerializer,
    )
    def get(self, request: Request, take: uuid.UUID) -> Response:
        pieces = KeptVideo.objects.filter(owner=_me(request), take=take)
        return Response(KeptTakeSerializer({"pieces": pieces}, context={"request": request}).data)

    @extend_schema(
        summary="Out of the cloud", description="What's on a phone stays.", responses={204: None}
    )
    def delete(self, request: Request, take: uuid.UUID) -> Response:
        cloud.remove(_me(request), take)
        return Response(status=status.HTTP_204_NO_CONTENT)
