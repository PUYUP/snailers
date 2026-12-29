"""What goes wrong in the database, said to the app."""

from typing import Any

from django.db import IntegrityError
from psycopg.errors import UniqueViolation
from rest_framework import status
from rest_framework.exceptions import APIException
from rest_framework.response import Response
from rest_framework.views import exception_handler


class AlreadyThere(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_detail = "There's one with this id already."
    default_code = "already_there"


def handle(error: Exception, context: dict[str, Any]) -> Response | None:
    """An app may choose the id of what it adds. The same one twice is a conflict, and none of
    our mistakes."""
    cause = error.__cause__
    if (
        isinstance(error, IntegrityError)
        and isinstance(cause, UniqueViolation)
        and (cause.diag.constraint_name or "").endswith("_pkey")
    ):
        error = AlreadyThere()
    return exception_handler(error, context)
