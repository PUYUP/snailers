"""Videos in the cloud: what PRO + Recording adds, and nobody but their maker gets."""

import datetime as dt
import uuid
from typing import Any

import pytest
from django.core.files.storage import default_storage
from django.utils import timezone
from rest_framework.test import APIClient

from apps.pro.models import Membership
from apps.users.models import User
from apps.video import cloud
from apps.video.models import KeptVideo
from tests.test_auth_flow import PASSWORD
from tests.test_feed import call, client_for
from tests.test_sound import M4A
from tests.test_sound_cloud import with_sound

CLOUD = "/api/v1/video/cloud"
SESSION = str(uuid.uuid4())


@pytest.fixture(autouse=True)
def selling(settings: Any) -> None:
    settings.PRO_ON_SALE = settings.SOUND_ON_SALE = True


@pytest.fixture
def ana(transactional_db) -> APIClient:
    return with_sound("ana")


@pytest.fixture
def budi(transactional_db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def put(url: str, what: bytes = M4A) -> int:
    path = "/" + url.split("/", 3)[3]
    return APIClient().generic("PUT", path, what, content_type="video/mp4").status_code


def keep(
    client: APIClient,
    take: str,
    *,
    key: str | None = None,
    began: int = 1_000,
    ms: int = 300_000,
    status: int = 204,
) -> str:
    key = key or str(uuid.uuid4())
    sent = call(client, "post", f"{CLOUD}/", {"id": key, "size": len(M4A), "ms": ms}, 201)
    if sent["url"] is None:
        return key
    assert put(sent["url"]) == 200
    data = {
        "token": sent["token"],
        "session": SESSION,
        "take": take,
        "title": "Tuesday",
        "began": began,
        "heard": True,
    }
    call(client, "post", f"{CLOUD}/claim/", data, status)
    if status == 204:
        call(client, "post", f"{CLOUD}/claim/", data, 204)  # the answer didn't arrive
    return key


def test_kept_for_who_recorded_it_and_nobody_else(ana, budi):
    take, other = str(uuid.uuid4()), str(uuid.uuid4())
    second = keep(ana, take, began=400_000, ms=60_000)
    keep(ana, take, key=second)  # it's here already
    first = keep(ana, take)
    keep(ana, other)
    mine = call(ana, "get", f"{CLOUD}/")
    assert (mine["used_ms"], mine["most_ms"], mine["next"]) == (660_000, 100 * 3_600_000, None)
    assert {one["id"] for one in mine["pieces"]} >= {first, second}
    assert mine["pieces"][0].items() >= {"session": SESSION, "title": "Tuesday"}.items()

    whole = call(ana, "get", f"{CLOUD}/{take}/")["pieces"]
    assert [one["id"] for one in whole] == [first, second]  # as it was recorded
    path = "/" + whole[0]["url"].split("/", 3)[3]
    assert b"".join(ana.get(path).streaming_content) == M4A

    assert call(budi, "get", f"{CLOUD}/{take}/") == {"pieces": []}
    assert call(budi, "get", f"{CLOUD}/")["pieces"] == []
    call(budi, "delete", f"{CLOUD}/{take}/", status=204)
    files = [one.file.name for one in KeptVideo.objects.filter(take=take)]
    assert len(files) == 2
    call(ana, "delete", f"{CLOUD}/{take}/", status=204)
    call(ana, "delete", f"{CLOUD}/{take}/", status=204)  # the answer didn't arrive
    assert not any(map(default_storage.exists, files))
    assert str(KeptVideo.objects.get().take) == other


def test_only_with_pro_and_recording(ana, budi):
    new = {"id": str(uuid.uuid4()), "size": len(M4A), "ms": 60_000}
    call(budi, "post", f"{CLOUD}/", new, 402)
    call(with_sound("cici", sound_until=None), "post", f"{CLOUD}/", new, 402)

    # Over: nothing is lost, and nothing is added.
    take = str(uuid.uuid4())
    keep(ana, take)
    Membership.objects.filter(user__email="ana@example.com").update(
        until=timezone.now() - dt.timedelta(days=1)
    )
    call(ana, "post", f"{CLOUD}/", new, 402)
    assert len(call(ana, "get", f"{CLOUD}/{take}/")["pieces"]) == 1


def test_there_is_room_for_so_many_hours(ana, monkeypatch):
    monkeypatch.setattr(cloud, "MOST_MS", 100_000)
    keep(ana, str(uuid.uuid4()), ms=60_000)
    new = {"id": str(uuid.uuid4()), "size": len(M4A), "ms": 60_000}
    call(ana, "post", f"{CLOUD}/", new, 409)
    # Two at once, each of which would have fitted.
    late = []
    for status in (204, 409):
        sent = call(ana, "post", f"{CLOUD}/", {**new, "id": str(uuid.uuid4()), "ms": 30_000}, 201)
        assert put(sent["url"]) == 200
        late.append((status, sent["token"]))
    for status, token in late:
        about = {"session": SESSION, "take": str(uuid.uuid4()), "title": "", "began": 1}
        call(ana, "post", f"{CLOUD}/claim/", {"token": token, **about, "heard": False}, status)
    assert cloud.used_ms(User.objects.get()) == 90_000


def test_only_a_video_that_can_be_as_large_as_it_is(ana):
    much = {"id": str(uuid.uuid4()), "size": 500 * 1024 * 1024, "ms": 60_000}
    call(ana, "post", f"{CLOUD}/", much, 400)
    # As large as the phone we try it on ever made them: 640 MB an hour.
    five = {"id": str(uuid.uuid4()), "size": 640_000_000 // 12, "ms": 300_000}
    call(ana, "post", f"{CLOUD}/", five, 201)
    call(ana, "get", f"{CLOUD}/?after=x", status=400)


def test_nobody_gets_at_someone_elses_by_its_id(ana):
    key = keep(ana, str(uuid.uuid4()))
    keep(with_sound("dodi"), str(uuid.uuid4()), key=key, status=400)
    assert KeptVideo.objects.get().owner.email == "ana@example.com"


def test_gone_with_the_account(ana):
    keep(ana, str(uuid.uuid4()))
    file = KeptVideo.objects.get().file.name
    call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not KeptVideo.objects.exists()
    assert not default_storage.exists(file)
