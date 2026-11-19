from drf_spectacular.utils import extend_schema
from rest_framework import generics

from apps.users.models import User
from apps.users.serializers import UserSerializer


@extend_schema(tags=["users"])
class MeView(generics.RetrieveUpdateAPIView[User]):
    """The authenticated user's own profile."""

    serializer_class = UserSerializer
    http_method_names = ["get", "patch", "head", "options"]

    def get_object(self) -> User:
        return self.request.user  # type: ignore[return-value]
