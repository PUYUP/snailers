"""
What the API answers has to be what `openapi/api.v1.yaml` says, down to the status: the app's
client is made from it, and takes nothing else. A like that was taken back once answered 200
where 204 was written, and in the app nothing could be taken back.
"""

import re
from functools import cache
from pathlib import Path
from typing import Any

import yaml
from jsonschema import Draft202012Validator

SPEC = Path(__file__).resolve().parents[2] / "openapi" / "api.v1.yaml"


def _plain(schema: Any) -> Any:
    """What may be null, the way JSON Schema says it."""
    if isinstance(schema, list):
        return [_plain(one) for one in schema]
    if not isinstance(schema, dict):
        return schema
    plain = {name: _plain(value) for name, value in schema.items() if name != "nullable"}
    return {"anyOf": [plain, {"type": "null"}]} if schema.get("nullable") is True else plain


@cache
def _spec() -> dict[str, Any]:
    return _plain(yaml.load(SPEC.read_text(), Loader=yaml.CSafeLoader))


@cache
def _paths() -> list[tuple[re.Pattern[str], str]]:
    """Those with the fewest names in them first: `feed/tags/` is no `feed/{id}/`."""
    return [
        (re.compile(re.sub(r"\\{\w+\\}", "[^/]+", re.escape(path))), path)
        for path in sorted(_spec()["paths"], key=lambda path: path.count("{"))
    ]


@cache
def _validator(path: str, method: str, status: str) -> Draft202012Validator | None:
    described = _spec()["paths"][path][method]["responses"][status]
    schema = described.get("content", {}).get("application/json", {}).get("schema")
    if schema is None:
        return None
    return Draft202012Validator({**schema, "components": _spec()["components"]})


def broken(answer: Any) -> str | None:
    """How an answer isn't as described, if it isn't."""
    asked, status = answer.request, answer.status_code
    if not 200 <= status < 300 or not asked["PATH_INFO"].startswith("/api/v1/"):
        return None
    method, address = asked["REQUEST_METHOD"].lower(), asked["PATH_INFO"]
    path = next((path for shape, path in _paths() if shape.fullmatch(address)), "")
    way = _spec()["paths"].get(path, {}).get(method)
    if way is None:
        return None  # not for the app: the store tells us of a payment, or so
    described = way["responses"]
    if str(status) not in described:
        return f"{method} {path} answered {status}, described as {'/'.join(described)}"
    validator = _validator(path, method, str(status))
    if validator is None:
        return f"{method} {path}: {status} with something in it" if answer.content else None
    wrong = [
        f"{'.'.join(map(str, error.absolute_path))}: {error.message[:200]}"
        for error in validator.iter_errors(answer.json())
    ]
    return f"{method} {path}: {'; '.join(wrong[:4])}" if wrong else None
