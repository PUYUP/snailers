from typing import cast

from django.core.files.storage import default_storage
from django.db import transaction
from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema
from rest_framework import generics, serializers, status
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.collection.services import erase_owner_data
from apps.core.uploads import claimed
from apps.journal.services import erase_owner_journal
from apps.live.services import erase_owner_live
from apps.pro.models import Membership
from apps.pro.tasks import forget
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
    password = serializers.CharField(required=False, help_text="The current password, to confirm.")
    email = serializers.CharField(
        required=False, help_text="Instead, for an account without a password: its address."
    )


def _confirm(user: User, given: dict[str, str]) -> None:
    """That they mean it: their password or, when there is none, their address typed out."""
    if user.has_usable_password():
        if not user.check_password(given.get("password", "")):
            raise serializers.ValidationError({"password": [_("That password isn't right.")]})
    elif given.get("email", "").strip().lower() != user.email.lower():
        raise serializers.ValidationError({"email": [_("That isn't the address of this account.")]})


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
        _confirm(user, serializer.validated_data)
        avatar = Profile.of(user).avatar.name
        user_id, subscribed = str(user.pk), Membership.objects.filter(user=user).exists()
        with transaction.atomic():
            erase_owner_live(user)
            erase_owner_data(user)
            erase_owner_journal(user)
            user.delete()
            if subscribed:
                transaction.on_commit(lambda: forget.delay(user_id))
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
    @extend_schema(
        summary="Set my avatar",
        request=AvatarSerializer,
        responses=ProfileSerializer,
    )
    def post(self, request: Request) -> Response:
        serializer = AvatarSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        me = cast(User, request.user)
        with claimed(me, serializer.validated_data["photo"], "avatars", square=True) as stored:
            profile = Profile.of(me)
            old = profile.avatar.name
            profile.avatar = stored.thumbnail
            profile.save(update_fields=["avatar", "updated_at"])
        # An avatar is never shown large.
        default_storage.delete(stored.image)
        if old:
            default_storage.delete(old)
        return Response(ProfileSerializer(profile, context={"request": request}).data)

    @extend_schema(summary="Remove my avatar", responses=ProfileSerializer)
    def delete(self, request: Request) -> Response:
        profile = Profile.of(request.user)  # type: ignore[arg-type]
        if old := profile.avatar.name:
            profile.avatar = ""
            profile.save(update_fields=["avatar", "updated_at"])
            transaction.on_commit(lambda: default_storage.delete(old))
        return Response(ProfileSerializer(profile, context={"request": request}).data)
