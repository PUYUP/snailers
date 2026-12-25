from typing import cast

from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core import uploads
from apps.core.api.v1.serializers import UploadCreateSerializer, UploadSerializer
from apps.users.models import User


class UploadView(APIView):
    @extend_schema(
        tags=["uploads"],
        summary="Where to put a photo",
        description="Photos go straight to the storage. Make it a JPEG without any metadata "
        "first: at most 2400 px, and a thumbnail of the same shape of at most 640 px.",
        request=UploadCreateSerializer,
        responses={201: UploadSerializer},
    )
    def post(self, request: Request) -> Response:
        serializer = UploadCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        upload = uploads.start(
            cast(User, request.user), request=request, **serializer.validated_data
        )
        return Response(UploadSerializer(upload).data, status.HTTP_201_CREATED)
