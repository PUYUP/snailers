"""The `?module=` query parameter, shared by every list that belongs to a hobby."""

from django.db.models import Model, QuerySet
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter
from rest_framework.exceptions import ValidationError
from rest_framework.request import Request

from apps.modules.registry import Module

MODULE_PARAMETER = OpenApiParameter(
    "module",
    OpenApiTypes.STR,
    enum=Module.values,
    description="Only this hobby's. Without it: every hobby's.",
)


def module_of(request: Request) -> str | None:
    value = request.query_params.get("module")
    if value and value not in Module.values:
        raise ValidationError({"module": [f"No hobby called {value!r}."]})
    return value or None


def by_module[M: Model](
    queryset: QuerySet[M], request: Request, field: str = "module"
) -> QuerySet[M]:
    value = module_of(request)
    return queryset.filter(**{field: value}) if value else queryset
