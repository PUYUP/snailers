from django.db import transaction
from drf_spectacular.utils import extend_schema
from rest_framework import generics, serializers, status
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.collection.services import erase_owner_data
from apps.users.api.v1.serializers import UserSerializer
from apps.users.models import User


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
        with transaction.atomic():
            erase_owner_data(user)
            user.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
