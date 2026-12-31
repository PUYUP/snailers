"""What the apps send."""

import io
import re
from collections.abc import Mapping
from typing import IO, Any

from rest_framework import parsers
from rest_framework.exceptions import ParseError

# The one way to write a NUL in JSON; after an even number of backslashes, or it's only a
# text about one.
_NUL = re.compile(rb"(?<!\\)(?:\\\\)*\\u0000")


class JSONParser(parsers.JSONParser):
    """Without a NUL anywhere: Postgres has no room for it, in a text nor in JSON."""

    def parse(
        self,
        stream: IO[Any],
        media_type: str | None = None,
        parser_context: Mapping[str, Any] | None = None,
    ) -> dict[str, Any]:
        body = stream.read()
        if _NUL.search(body):
            raise ParseError
        try:
            return super().parse(io.BytesIO(body), media_type, parser_context)
        except RecursionError as error:  # thousands of lists in each other
            raise ParseError from error
