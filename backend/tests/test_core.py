import datetime as dt
import hashlib
import json
import logging
import time
import uuid
from types import SimpleNamespace
from typing import Any
from urllib.parse import parse_qs, urlsplit

import pytest
from django.core.cache import cache
from django.utils import translation
from rest_framework.test import APIClient
from storages.backends.s3 import S3Storage

from apps.collection.models import Item
from apps.core import media
from apps.core.jsonlog import JSONFormatter
from apps.core.parallel import side_by_side
from apps.users.models import User


def test_json_formatter_includes_extra_and_exception():
    try:
        raise ValueError("boom")
    except ValueError:
        record = logging.LogRecord("app", logging.ERROR, __file__, 1, "failed %s", ("x",), None)
        import sys

        record.exc_info = sys.exc_info()
    record.user_id = "u1"
    payload = json.loads(JSONFormatter().format(record))
    assert payload["msg"] == "failed x"
    assert payload["level"] == "ERROR"
    assert payload["user_id"] == "u1"
    assert "ValueError: boom" in payload["exc"]


@pytest.mark.django_db
def test_create_user_normalises_email():
    user = User.objects.create_user("Shelly@Example.COM", "pw-123456")
    assert user.email == "shelly@example.com"
    assert not user.is_staff
    assert user.check_password("pw-123456")


@pytest.mark.django_db
def test_create_superuser():
    admin = User.objects.create_superuser("root@example.com", "pw-123456")
    assert admin.is_staff
    assert admin.is_superuser


def test_create_user_requires_email():
    with pytest.raises(ValueError, match="Email is required"):
        User.objects.create_user("", "pw")


# ------------------------------------------------- the same thing, sent twice ----


def _new_material(client: APIClient, name: str, key: str | None) -> Any:
    headers = {} if key is None else {"Idempotency-Key": key}
    return client.post(
        "/api/v1/collection/items/",
        {"kind": "consumable", "name": name},
        format="json",
        headers=headers,
    )


@pytest.fixture
def me(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user)
    return client


def test_what_is_sent_again_is_not_done_again(me):
    key = str(uuid.uuid4())
    first = _new_material(me, "Cats", key)
    assert first.status_code == 201
    again = _new_material(me, "Cats", key)
    assert again.status_code == 201
    assert again.json() == first.json()
    assert again.headers["Content-Type"] == first.headers["Content-Type"]
    assert Item.objects.count() == 1

    # Two sheets on purpose are two sheets; and an older app names nothing.
    assert _new_material(me, "Cats", str(uuid.uuid4())).status_code == 201
    assert _new_material(me, "Cats", None).status_code == 201
    assert _new_material(me, "Cats", None).status_code == 201
    assert _new_material(me, "Cats", "not a name").status_code == 201
    assert Item.objects.count() == 5


def test_what_was_refused_can_be_sent_again(me):
    key = str(uuid.uuid4())
    assert _new_material(me, "", key).status_code == 400
    assert _new_material(me, "Cats", key).status_code == 201
    assert Item.objects.count() == 1


def test_a_second_try_waits_for_the_first(me, monkeypatch):
    key = str(uuid.uuid4())
    waited: list[float] = []
    monkeypatch.setattr("apps.core.middleware.time.sleep", waited.append)
    digest = hashlib.sha256(f"{key} /api/v1/collection/items/".encode()).hexdigest()
    cache.add(f"once:{digest}:busy", 1)
    assert _new_material(me, "Cats", key).status_code == 503
    assert 4 <= sum(waited) <= 6
    assert Item.objects.count() == 0

    # The first one's answer comes in while the second is waiting.
    sheet = _new_material(me, "Cats", None)
    monkeypatch.setattr(
        "apps.core.middleware.time.sleep",
        lambda _: cache.set(f"once:{digest}", (201, "application/json", sheet.content)),
    )
    assert _new_material(me, "Cats", key).json() == sheet.json()
    assert Item.objects.count() == 1


# ----------------------------------------------------------------- side by side ----


def test_side_by_side_keeps_the_order_and_the_language() -> None:
    def answer(number: int) -> tuple[int, str]:
        time.sleep(0.02 * (5 - number))  # the first is done last
        return number, translation.gettext("Sunday")

    with translation.override("id"):
        began = time.perf_counter()
        assert side_by_side(answer, range(5)) == [(n, "Minggu") for n in range(5)]
    assert time.perf_counter() - began < 0.3  # one after the other: a bit more
    assert side_by_side(str, []) == []


def test_side_by_side_does_all_before_it_says_what_went_wrong() -> None:
    done: list[int] = []

    def fail_first(number: int) -> None:
        if number == 0:
            raise ValueError("the first")
        done.append(number)

    with pytest.raises(ValueError, match="the first"):
        side_by_side(fail_first, range(6))
    assert sorted(done) == [1, 2, 3, 4, 5]


# ------------------------------------------------------------ what can't be read ----


@pytest.mark.django_db
def test_json_that_goes_on_inside_itself_for_ever(user: User) -> None:
    client = APIClient()
    client.force_authenticate(user)
    for depth in (900, 200_000):
        body = b'{"kind": "consumable", "name": ' + b"[" * depth + b"]" * depth + b"}"
        answer = client.generic(
            "POST", "/api/v1/collection/items/", body, content_type="application/json"
        )
        assert answer.status_code == 400


BUCKET = {
    "bucket_name": "snailog-media",
    "endpoint_url": "https://abc123.r2.example.com",
    "region_name": "auto",
    "access_key": "AKID",
    "secret_key": "very/secret+",
    "querystring_expire": 2 * media.SIGNED_URL_WINDOW + 5 * 60,
}


def test_a_picture_for_many_has_an_address_of_the_storage_itself(settings, monkeypatch):
    """The same as the storage's own library signs it, but steady for hours."""
    settings.MEDIA_SIGNED_BY_STORAGE = True
    storage = S3Storage(**BUCKET, client_config=settings.MEDIA_CLIENT_CONFIG)
    monkeypatch.setattr(media, "default_storage", storage)
    now = 83_277 * media.SIGNED_URL_WINDOW + 60
    monkeypatch.setattr("apps.core.media.time.time", lambda: now)
    for cached in (media._straight, media._storage_base, media._day_key):
        cached.cache_clear()
    name = "collection/2027/ab cd~é_thumb.jpg"
    try:
        url = media.shown_url(SimpleNamespace(name=name))
        now += media.SIGNED_URL_WINDOW - 90
        assert media.shown_url(SimpleNamespace(name=name)) == url
        now += 30
        assert media.shown_url(SimpleNamespace(name=name)) != url
    finally:
        for cached in (media._straight, media._storage_base, media._day_key):
            cached.cache_clear()

    address, _, behind = url.partition("#")
    assert behind == "+ab%20cd~%C3%A9_thumb"
    since = parse_qs(urlsplit(address).query)["X-Amz-Date"][0]
    then = dt.datetime.strptime(since, "%Y%m%dT%H%M%SZ")
    assert then.replace(tzinfo=dt.UTC).timestamp() % media.SIGNED_URL_WINDOW == (
        media.SIGNED_URL_WINDOW - 5 * 60
    )
    monkeypatch.setattr("botocore.auth.get_current_datetime", lambda *_, **__: then)
    theirs = storage.url(name)
    assert urlsplit(address)[:3] == urlsplit(theirs)[:3]
    assert parse_qs(urlsplit(address).query) == parse_qs(urlsplit(theirs).query)
