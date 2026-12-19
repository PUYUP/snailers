import uuid

from django.core.files.storage import default_storage
from django.db import transaction
from drf_spectacular.utils import extend_schema
from PIL import Image
from rest_framework import generics, serializers, status
from rest_framework.parsers import MultiPartParser
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.collection.services import erase_owner_data
from apps.core.images import process_photo
from apps.live.services import erase_owner_live
from apps.users.api.v1.serializers import AvatarSerializer, ProfileSerializer, UserSerializer
from apps.users.models import Profile, User


@extend_schema(tags=["users"])
class MeView(generics.RetrieveUpdateAPIView[User]):
    """The authenticated user's own profile."""

    serializer_class = UserSerializer
    http_method_names = ["get", "patch", "head", "options"]

    def get_object(self) -> User:
        return self.request.user  # type: ignore[return-value]


class DeleteAccountSerializer(serializers.Serializer[dict[str, str]]):
    password = serializers.CharField(help_text="The current password, to confirm.")


@extend_schema(tags=["users"])
class DeleteAccountView(APIView):
    """Permanently erase the account and everything in it (collection, its history, photos)."""

    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "delete_account"

    @extend_schema(
        summary="Delete my account and all its data",
        request=DeleteAccountSerializer,
        responses={204: None},
    )
    def post(self, request: Request) -> Response:
        serializer = DeleteAccountSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user: User = request.user  # type: ignore[assignment]
        if not user.check_password(serializer.validated_data["password"]):
            raise serializers.ValidationError({"password": ["That password isn't right."]})
        avatar = Profile.of(user).avatar.name
        with transaction.atomic():
            erase_owner_live(user)
            erase_owner_data(user)
            user.delete()
            if avatar:
                transaction.on_commit(lambda: default_storage.delete(avatar))
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["users"])
class ProfileView(generics.RetrieveUpdateAPIView[Profile]):
    """What others see of me: @handle, name, bio, avatar. Never the email."""

    serializer_class = ProfileSerializer
    http_method_names = ["get", "patch", "head", "options"]

    def get_object(self) -> Profile:
        return Profile.of(self.request.user)  # type: ignore[arg-type]


@extend_schema(tags=["users"])
class AvatarView(APIView):
    parser_classes = (MultiPartParser,)

    @extend_schema(
        summary="Set my avatar (cropped to a square, no metadata kept)",
        request={"multipart/form-data": AvatarSerializer},
        responses=ProfileSerializer,
    )
    def post(self, request: Request) -> Response:
        serializer = AvatarSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            processed = process_photo(serializer.validated_data["image"], square=True)
        except (OSError, ValueError, Image.DecompressionBombError) as error:
            raise serializers.ValidationError(
                {"image": ["This file isn't a photo we can read."]}
            ) from error
        profile = Profile.of(request.user)  # type: ignore[arg-type]
        old = profile.avatar.name
        profile.avatar.save(f"{uuid.uuid7().hex}.jpg", processed.thumbnail, save=True)
        if old:
            transaction.on_commit(lambda: default_storage.delete(old))
        return Response(ProfileSerializer(profile, context={"request": request}).data)

    @extend_schema(summary="Remove my avatar", responses=ProfileSerializer)
    def delete(self, request: Request) -> Response:
        profile = Profile.of(request.user)  # type: ignore[arg-type]
        if old := profile.avatar.name:
            profile.avatar = ""
            profile.save(update_fields=["avatar", "updated_at"])
            transaction.on_commit(lambda: default_storage.delete(old))
        return Response(ProfileSerializer(profile, context={"request": request}).data)
