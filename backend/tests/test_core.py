import hashlib
import json
import logging
import uuid
from typing import Any

import pytest
from django.core.cache import cache
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.core.jsonlog import JSONFormatter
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
