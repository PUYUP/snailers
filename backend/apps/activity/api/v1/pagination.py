import datetime as dt
import uuid
from base64 import urlsafe_b64decode, urlsafe_b64encode
from collections.abc import Sequence
from typing import Any, NamedTuple, cast

from django.db.models import QuerySet
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.utils.urls import replace_query_param

from apps.activity import queries
from apps.core.api.pagination import CursorPagination
from apps.users.models import User


class ActivityPagination(CursorPagination):
    ordering = "-occurred_at"


class _Place(NamedTuple):
    """Where a page begins: at the how manieth of the hundred that come after one."""

    at: int = 0
    before: tuple[dt.datetime, uuid.UUID] | None = None
    # Whose the last ones before that hundred are, and how many in a row.
    who: uuid.UUID | None = None
    row: int = 0

    def written(self) -> str:
        said = [str(self.at)]
        if self.before:
            said += [self.before[0].isoformat(), self.before[1].hex]
            said += [self.who.hex if self.who else "", str(self.row)]
        return urlsafe_b64encode("~".join(said).encode()).decode()

    @classmethod
    def read(cls, written: str) -> _Place:
        said = urlsafe_b64decode(written.encode()).decode().split("~")
        if len(said) == 1:
            return cls(cls._count(said[0]))
        at, moment, one, who, row = said
        when = dt.datetime.fromisoformat(moment)
        if when.tzinfo is None:
            raise ValueError(moment)
        last = uuid.UUID(who) if who else None
        return cls(cls._count(at), (when, uuid.UUID(one)), last, cls._count(row))

    @staticmethod
    def _count(said: str) -> int:
        if not 0 <= int(said) <= 1_000_000:
            raise ValueError(said)
        return int(said)


class ForYouPagination(ActivityPagination):
    """In the order of `queries.for_you`, and not too much of one person in a row. That's done
    with a hundred of them at a time: with one page, who shares a lot at once would fill it."""

    _next: _Place | None = None

    def paginate_queryset(
        self, queryset: QuerySet[Any] | Sequence[Any], request: Request, view: Any = None
    ) -> list[Any]:
        self.base_url = request.build_absolute_uri()
        activities = cast("QuerySet[Any]", queryset)
        size, place = self.get_page_size(request) or 0, self._asked(request)
        rows = queries.for_you(activities, cast(User, request.user), place.before)
        some, more = rows[: queries.AT_ONCE], len(rows) > queries.AT_ONCE
        spread, who, row = queries.apart(some, place.who, place.row)
        cards = activities.in_bulk([one.pk for one in spread[place.at : place.at + size]])
        if place.at + size < len(spread):
            self._next = place._replace(at=place.at + size)
        elif more:
            self._next = _Place(before=(some[-1].near_at, some[-1].pk), who=who, row=row)
        return [cards[one.pk] for one in spread[place.at : place.at + size] if one.pk in cards]

    def _asked(self, request: Request) -> _Place:
        written = request.query_params.get(self.cursor_query_param)
        try:
            return _Place.read(written) if written else _Place()
        except ValueError, OverflowError:
            raise NotFound(self.invalid_cursor_message) from None

    def get_next_link(self) -> str | None:
        if self._next is None or self.base_url is None:
            return None
        return replace_query_param(self.base_url, self.cursor_query_param, self._next.written())

    def get_previous_link(self) -> None:
        return None
