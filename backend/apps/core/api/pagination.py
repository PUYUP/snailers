from collections.abc import Sequence
from typing import Any

from django.db.models import QuerySet
from rest_framework import pagination
from rest_framework.request import Request
from rest_framework.response import Response


class CursorPagination(pagination.CursorPagination):
    """
    Cursor pagination is the default: O(1) per page on large tables and stable under
    concurrent inserts (no skipped/duplicated rows for infinite-scroll lists on mobile).
    Views that need it can still opt into page-number pagination explicitly.
    """

    ordering = "-created_at"
    page_size_query_param = "page_size"
    max_page_size = 100


class PlainListPagination(pagination.LimitOffsetPagination):
    """For a list that began without pages: the answer stays the rows and nothing else, as
    the apps out there expect. Never more than a hundred; `offset` gives the ones after."""

    default_limit = 100
    max_limit = 100
    _farthest = 1_000_000

    def paginate_queryset(
        self, queryset: QuerySet[Any] | Sequence[Any], request: Request, view: Any = None
    ) -> list[Any]:
        limit = self.get_limit(request) or self.default_limit
        offset = min(self.get_offset(request), self._farthest)
        return list(queryset[offset : offset + limit])

    def get_paginated_response(self, data: Any) -> Response:
        return Response(data)

    def get_paginated_response_schema(self, schema: dict[str, Any]) -> dict[str, Any]:
        return schema
