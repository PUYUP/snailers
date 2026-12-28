"""The `?show=` query parameter of the feed: only what was made live, only creations, only
pages of digital journals."""

from django.db.models import Q
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter
from rest_framework.exceptions import ValidationError
from rest_framework.request import Request

from apps.collection.models import Item

LIVE, CREATION, PAGE, MADE = SHOW = ("live", "creation", "page", "made")

SHOW_PARAMETER = OpenApiParameter(
    "show",
    OpenApiTypes.STR,
    enum=SHOW,
    description="Only what was made live, creations that weren't, pages of digital journals, "
    "or (`made`) all creations, live or not. Without it: everything.",
)


def shown_only(request: Request) -> str | None:
    value = request.query_params.get("show")
    if value and value not in SHOW:
        raise ValidationError({"show": [f"One of {', '.join(SHOW)}."]})
    return value or None


def items_that_show(request: Request) -> Q:
    creation = Q(kind=Item.Kind.CREATION)
    match shown_only(request):
        case "live":
            return creation & Q(live_session__isnull=False)
        case "creation":
            return creation & Q(live_session__isnull=True)
        case "made":
            return creation
        case "page":
            return Q(kind=Item.Kind.PAGE)
        case _:
            return Q()
