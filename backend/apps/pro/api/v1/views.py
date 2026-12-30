"""snailog PRO REST API v1: what I have, and what RevenueCat tells us."""

import hmac
import logging
from typing import Any, cast

from django.conf import settings
from django.http import Http404
from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.exceptions import APIException, AuthenticationFailed
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.pro import plans, store, tasks
from apps.pro.api.v1.serializers import ProSerializer
from apps.users.models import User

logger = logging.getLogger(__name__)


def _mine(user: User) -> Response:
    kept = plans.membership(user)
    data: dict[str, Any] = {
        "on_sale": plans.on_sale(),
        "member": kept is not None,
        "customer": user.pk,
        "until": kept and kept.until,
        "renews": kept is not None and kept.renews,
        "trial": kept is not None and kept.trial,
        "plan": kept.plan if kept else "",
        "sound": plans.keeps_sound(user),
        "sound_on_sale": plans.sound_on_sale(),
        "store": kept.store if kept else "",
    }
    return Response(ProSerializer(data).data)


class StoreAway(APIException):
    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    default_detail = "The store can't be reached right now. Try again in a moment."
    default_code = "store_away"


@extend_schema(tags=["pro"])
class ProView(APIView):
    @extend_schema(summary="My snailog PRO", responses=ProSerializer)
    def get(self, request: Request) -> Response:
        return _mine(cast(User, request.user))


@extend_schema(tags=["pro"])
class RefreshView(APIView):
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "pro_refresh"

    @extend_schema(
        summary="My snailog PRO, asked of the store: right after buying or restoring",
        request=None,
        responses=ProSerializer,
    )
    def post(self, request: Request) -> Response:
        user = cast(User, request.user)
        try:
            store.sync(user.pk)
        except OSError as error:
            logger.warning("RevenueCat can't be asked: %s", error)
            raise StoreAway from error
        return _mine(user)


class EventsView(APIView):
    """RevenueCat's webhook. An event only says whom to ask about, so its kind, its order and
    how often it comes don't matter."""

    authentication_classes = ()
    permission_classes = (AllowAny,)
    throttle_classes = ()

    @extend_schema(exclude=True)
    def post(self, request: Request) -> Response:
        expected = settings.REVENUECAT_WEBHOOK_AUTH
        if not expected:
            raise Http404
        given = request.headers.get("Authorization", "")
        if not hmac.compare_digest(given.encode(), expected.encode()):
            raise AuthenticationFailed
        event = request.data.get("event") if isinstance(request.data, dict) else None
        if isinstance(event, dict):
            for user_id in store.people_in(event):
                tasks.sync.delay(str(user_id))
        return Response(status=status.HTTP_200_OK)
