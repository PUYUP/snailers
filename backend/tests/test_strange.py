"""Whatever is sent, the server says what's wrong with it: never a 500. Every way to call the
API, from its own description, with each of its fields made strange in turn."""

import json
import logging
import uuid
from collections.abc import Iterator
from functools import cache
from pathlib import Path
from typing import Any

import pytest
import yaml
from django.db import transaction
from django.test import Client
from rest_framework.test import APIClient

from apps.collection.models import ItemPart, ItemPhoto, Lot, Usage
from apps.comments.models import Comment
from apps.journal.models import Made
from apps.live.models import LiveSession, LiveUpdate, PlannedLive
from apps.users.models import User
from tests.test_hundreds import PAGE, Hoard
from tests.test_journal import ENTITIES, THINGS, book

SPEC = Path(__file__).resolve().parents[2] / "openapi" / "api.v1.yaml"
HUGE = 10**20
ODD: list[Any] = [None, "", "x" * 3000, "\x00", "🐌\u202e", -1, HUGE, 1.5, True, [], [None], {}]
IN_ADDRESS = ["", "x" * 300, "%00", "%F0%9F%90%8C", "-1", str(HUGE), "a,b", "%25", "9999-99-99"]


@cache
def _spec() -> dict[str, Any]:
    return yaml.safe_load(SPEC.read_text())


def _whole(schema: dict[str, Any]) -> dict[str, Any]:
    """Without the references."""
    if "$ref" in schema:
        return _whole(_spec()["components"]["schemas"][schema["$ref"].rsplit("/", 1)[1]])
    for several in ("allOf", "oneOf", "anyOf"):
        if several in schema:
            return {**_whole(schema[several][0]), "nullable": schema.get("nullable", False)}
    return schema


def _sample(schema: dict[str, Any], depth: int = 0) -> Any:
    schema = _whole(schema)
    if "enum" in schema:
        return schema["enum"][0]
    match schema.get("type"):
        case "object" | None:
            properties = schema.get("properties", {}) if depth < 4 else {}
            return {name: _sample(of, depth + 1) for name, of in properties.items()}
        case "array":
            return [_sample(schema["items"], depth + 1)]
        case "integer":
            return max(1, schema.get("minimum", 1))
        case "number":
            return 1.0
        case "boolean":
            return True
    return {
        "uuid": str(uuid.uuid4()),
        "date-time": "2026-12-01T10:00:00Z",
        "date": "2026-12-01",
        "uri": "https://example.com/",
        "email": "a@example.com",
        "decimal": "1.50",
    }.get(schema.get("format", ""), "x")


def _places(body: Any, at: tuple[Any, ...] = ()) -> Iterator[tuple[Any, ...]]:
    yield at
    if isinstance(body, dict | list):
        for key, value in body.items() if isinstance(body, dict) else enumerate(body):
            yield from _places(value, (*at, key))


def _odd_ones(body: Any) -> Iterator[tuple[tuple[Any, ...], Any]]:
    """Each place in it, with some of the odd things in turn: all of them everywhere takes a
    minute, and found nothing more."""
    for number, at in enumerate(_places(body)):
        for odd in ODD[number % 3 :: 3]:
            yield at, odd


def _with(body: Any, at: tuple[Any, ...], odd: Any) -> Any:
    if not at:
        return odd
    copy = dict(body) if isinstance(body, dict) else list(body)
    copy[at[0]] = _with(body[at[0]], at[1:], odd)
    return copy


class _Known:
    """What there is to ask about, by the place it has in the address."""

    def __init__(self, hoard: Hoard) -> None:
        me, one = hoard.me, hoard.one
        mine = LiveSession.objects.create(owner=me, creation=one["mine"])
        lot = Lot.objects.create(item=one["mine washi"], units=2)
        said = Comment.objects.create(item=one["mine"], author=me, text="Hm")
        by_id = {
            "collection/items": one["mine washi"],
            "collection/lots": lot,
            "collection/parts": ItemPart.objects.filter(item=one["mine washi"])[0],
            "collection/photos": ItemPhoto.objects.filter(item=one["mine"])[0],
            "collection/usages": Usage.objects.filter(creation=one["mine"])[0],
            "feed/comments": said,
            "feed/drawer": one["hers washi"],
            "feed": one["hers"],
            "journal/made": Made.objects.filter(owner=hoard.ana)[0],
            "journal/shown": one["hers page"],
            "live/planned": PlannedLive.objects.all()[0],
            "live": mine,
            "public/items": one["hers"],
        }
        self.by_id = {place: str(row.pk) for place, row in by_id.items()}
        self.by_name = {
            "handle": "ana",
            "name": "tag1",
            "key": PAGE,
            "page": PAGE,
            "at": "0",
            "update_id": str(LiveUpdate.objects.create(session=mine, note="x").pk),
        }
        self.fields = {
            "creation": str(one["mine"].pk),
            "material": self.by_id["collection/items"],
            "part": self.by_id["collection/parts"],
            "parent_id": str(hoard.said["hers"].pk),
        }

    def of(self, path: str, name: str) -> str:
        if name in self.by_name:
            return self.by_name[name]
        for place, known in self.by_id.items():
            if path.startswith(f"/api/v1/{place}/{{"):
                return known
        return str(uuid.uuid4())


def _calls(path: str, way: dict[str, Any], known: _Known) -> Iterator[tuple[str, Any]]:
    parameters = way.get("parameters", [])
    names = [one["name"] for one in parameters if one["in"] == "path"]
    asked = [one["name"] for one in parameters if one["in"] == "query"]
    good = {name: known.of(path, name) for name in names}
    address = path.format(**good)
    schema = way.get("requestBody", {}).get("content", {}).get("application/json", {}).get("schema")
    body = _sample(schema) if schema else None
    if isinstance(body, dict):
        body.pop("id", None)
        body |= {name: value for name, value in known.fields.items() if name in body}
    yield address, body
    for name in names:
        for odd in IN_ADDRESS:
            if odd:
                yield path.format(**{**good, name: odd}), body
    needed = "&".join(
        f"{one['name']}={_sample(one['schema'])}"
        for one in parameters
        if one["in"] == "query" and one.get("required")
    )
    for name in asked:
        for odd in IN_ADDRESS:
            yield f"{address}?{needed}&{name}={odd}", body
    if schema:
        for at, odd in _odd_ones(body):
            yield address, _with(body, at, odd)
        required = _whole(schema).get("required", [])
        if isinstance(body, dict):
            yield address, {name: body[name] for name in required if name in body}


def _ways() -> list[tuple[str, str]]:
    return [
        (path, method)
        for path, ways in _spec()["paths"].items()
        for method in ways
        if method in ("get", "post", "put", "patch", "delete")
    ]


def _journal() -> Iterator[tuple[str, str, Any]]:
    """What the description says little about: the drawings and the pages of a journal."""
    page = {
        "base": 0,
        "paper": {"id": "grid", "color": 0xFFFFFFFF, "photo": {"id": "p1", "part": [0, 0, 1, 1]}},
        "order": [one["id"] for one in THINGS],
        "things": THINGS,
    }
    for at, odd in _odd_ones(page):
        yield "put", f"/api/v1/journal/pages/{PAGE}/", _with(page, at, odd)
    for change in (
        book(pages=("a", "b")),
        *({"kind": kind, "key": "k", "base": 0, "data": data} for kind, data in ENTITIES.items()),
    ):
        for at, odd in _odd_ones(change):
            yield "post", "/api/v1/journal/changes/", {"changes": [_with(change, at, odd)]}


@pytest.mark.django_db
@pytest.mark.parametrize("part", range(4))
def test_nothing_in_a_journal_is_a_server_error(part, caplog):
    caplog.set_level(logging.CRITICAL)
    client = APIClient(raise_request_exception=False)
    client.force_authenticate(User.objects.create(email="a@example.com"))
    broken = {}
    for method, address, body in list(_journal())[part::4]:
        before = transaction.savepoint_create()
        answer = getattr(client, method)(address, body, format="json")
        transaction.savepoint_rollback(before)
        if answer.status_code >= 500:
            broken[str(answer.exc_info[1])[:90]] = json.dumps(body)[:600]
    assert not broken, "\n".join(f"{what}\n    {how}" for what, how in broken.items())


@pytest.mark.django_db
@pytest.mark.parametrize("part", range(8))
def test_nothing_sent_is_a_server_error(part, settings, caplog):
    settings.PRO_FOR_SALE = False
    settings.REST_FRAMEWORK = {**settings.REST_FRAMEWORK, "DEFAULT_THROTTLE_CLASSES": []}
    hoard = Hoard()
    hoard.more(2)
    known = _Known(hoard)
    caplog.set_level(logging.CRITICAL)
    client = APIClient(raise_request_exception=False)
    client.force_authenticate(hoard.me)
    broken = {}
    for path, method in _ways()[part::8]:
        for address, body in _calls(path, _spec()["paths"][path][method], known):
            before = transaction.savepoint_create()
            sent = {} if method == "get" else {"data": body, "format": "json"}
            answer = getattr(client, method)(address, **sent)
            transaction.savepoint_rollback(before)
            if answer.status_code >= 500 and answer.status_code != 503:
                error = answer.exc_info[1] if getattr(answer, "exc_info", None) else ""
                broken[f"{method} {path} {type(error).__name__}: {str(error)[:90]}"] = (
                    address[:200],
                    json.dumps(body)[:300],
                )
    assert not broken, "\n".join(f"{what}\n    {how}" for what, how in broken.items())


@pytest.mark.django_db
def test_no_address_of_the_web_is_a_server_error(caplog):
    caplog.set_level(logging.CRITICAL)
    hoard = Hoard()
    hoard.more(2)
    browser = Client(raise_request_exception=False)
    places = ["/u/journal/ana/", "/u/journal/nobody/", f"/s/{hoard.one['hers'].pk}/", "/"]
    names = ("show", "page", "tag", "kind", "q", "after", "cursor")
    broken = {
        address: answer.status_code
        for place in places
        for name in names
        for odd in IN_ADDRESS
        if (answer := browser.get(address := f"{place}?{name}={odd}")).status_code >= 500
    }
    broken |= {
        address: answer.status_code
        for odd in IN_ADDRESS
        for address in (f"/u/journal/{odd}/", f"/u/{odd}/ana/", f"/s/{odd}/", f"/{odd}/")
        if (answer := browser.get(address)).status_code >= 500
    }
    assert not broken
