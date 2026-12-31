"""Who is asking: the access token of the app's requests."""

from typing import Any

from allauth.headless.adapter import get_adapter
from allauth.headless.contrib.rest_framework.authentication import JWTTokenAuthentication
from django.core.exceptions import ObjectDoesNotExist
from rest_framework.exceptions import AuthenticationFailed

from apps.users.models import User


def is_here(user: User) -> bool:
    """Whether there still is an account behind a token, one that may be used. The token itself
    can't tell: it counts for a few more minutes after someone was suspended, or left."""
    try:
        return user.is_active  # looked up now: allauth leaves that for later
    except ObjectDoesNotExist:
        return False


class AccountAuthentication(JWTTokenAuthentication):
    def authenticate_credentials(self, key: str) -> tuple[User, Any]:
        user, payload = super().authenticate_credentials(key)
        if not is_here(user):
            raise AuthenticationFailed(get_adapter().error_messages["invalid_token"])
        return user, payload
