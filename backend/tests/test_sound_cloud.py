"""Whole recordings in the cloud: what PRO + Recording adds."""

import base64
import datetime as dt
import uuid
from typing import Any

import pytest
from django.core.files.storage import default_storage
from django.utils import timezone
from rest_framework.test import APIClient

from apps.pro.models import Membership
from apps.sound import cloud
from apps.sound.models import Kept, Share
from apps.users.models import User
from tests.test_auth_flow import PASSWORD
from tests.test_feed import FEED, call, client_for
from tests.test_sound import M4A, SOUND, put
from tests.test_sound_shares import heard, made_live, share

CLOUD = f"{SOUND}/cloud"


@pytest.fixture(autouse=True)
def selling(settings: Any) -> None:
    settings.PRO_ON_SALE = settings.SOUND_ON_SALE = True


def with_sound(name: str, **more: Any) -> APIClient:
    client = client_for(f"{name}@example.com", name, name=name.title())
    soon = timezone.now() + dt.timedelta(days=30)
    user = User.objects.get(email=f"{name}@example.com")
    Membership.objects.create(user=user, until=soon, **{"sound_until": soon, **more})
    return client


@pytest.fixture
def ana(transactional_db) -> APIClient:
    return with_sound("ana")


@pytest.fixture
def budi(transactional_db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def keep(
    client: APIClient,
    about: str,
    *,
    key: str | None = None,
    kind: str = "live",
    began: int = 1_000,
    ms: int = 60_000,
    status: int = 204,
) -> str:
    key = key or str(uuid.uuid4())
    sent = call(client, "post", f"{CLOUD}/", {"id": key, "size": len(M4A), "ms": ms}, 201)
    if sent["url"] is None:
        return key
    assert put(sent["url"]) == 200
    data = {
        "token": sent["token"],
        "kind": kind,
        "about": about,
        "title": "Tuesday",
        "began": began,
        "levels": base64.b64encode(b"\x09" * (ms // 500)).decode(),
    }
    call(client, "post", f"{CLOUD}/claim/", data, status)
    if status == 204:
        call(client, "post", f"{CLOUD}/claim/", data, 204)  # the answer didn't arrive
    return key


def test_kept_for_who_recorded_it_and_nobody_else(ana, budi):
    first = keep(ana, "p1", kind="page", began=90_000)
    keep(ana, "p1", kind="page", key=first)  # it's here already
    second = keep(ana, "p1", kind="page", began=5_000, ms=30_000)
    mine = call(ana, "get", f"{CLOUD}/")
    assert (mine["used_ms"], mine["most_ms"], mine["next"]) == (90_000, 500 * 3_600_000, None)
    assert {one["id"] for one in mine["pieces"]} == {first, second}
    assert mine["pieces"][0]["title"] == "Tuesday"

    whole = call(ana, "get", f"{CLOUD}/page/p1/")["pieces"]
    assert [one["id"] for one in whole] == [second, first]  # as it was recorded
    assert len(base64.b64decode(whole[0]["levels"])) == 60
    path = "/" + whole[0]["url"].split("/", 3)[3]
    assert b"".join(ana.get(path).streaming_content) == M4A

    assert call(budi, "get", f"{CLOUD}/page/p1/") == {"pieces": []}
    assert call(budi, "get", f"{CLOUD}/")["pieces"] == []
    call(budi, "delete", f"{CLOUD}/page/p1/", status=204)
    files = [one.file.name for one in Kept.objects.all()]
    assert len(files) == 2
    call(ana, "delete", f"{CLOUD}/page/p1/", status=204)
    assert not Kept.objects.exists()
    assert not any(map(default_storage.exists, files))


def test_only_with_pro_and_sound(ana, budi, settings):
    new = {"id": str(uuid.uuid4()), "size": len(M4A), "ms": 60_000}
    call(budi, "post", f"{CLOUD}/", new, 402)
    pro_alone = with_sound("cici", sound_until=None)
    call(pro_alone, "post", f"{CLOUD}/", new, 402)
    assert call(pro_alone, "get", "/api/v1/pro/")["sound"] is False
    assert call(ana, "get", "/api/v1/pro/")["sound"] is True

    # Over: nothing is lost, and nothing is added.
    keep(ana, "s1")
    Membership.objects.filter(user__email="ana@example.com").update(
        until=timezone.now() - dt.timedelta(days=1)
    )
    call(ana, "post", f"{CLOUD}/", new, 402)
    assert len(call(ana, "get", f"{CLOUD}/live/s1/")["pieces"]) == 1

    settings.SOUND_ON_SALE = False
    assert call(budi, "get", "/api/v1/pro/")["sound_on_sale"] is False


def test_there_is_room_for_so_many_hours(ana, monkeypatch):
    monkeypatch.setattr(cloud, "MOST_MS", 100_000)
    late: list[tuple[str, int, str]] = []
    keep(ana, "s1", ms=60_000)
    new = {"id": str(uuid.uuid4()), "size": len(M4A), "ms": 60_000}
    call(ana, "post", f"{CLOUD}/", new, 409)
    # Two at once, each of which would have fitted.
    for about, status in (("s2", 204), ("s3", 409)):
        waiting = call(
            ana, "post", f"{CLOUD}/", {**new, "id": str(uuid.uuid4()), "ms": 30_000}, 201
        )
        assert put(waiting["url"]) == 200
        late.append((about, status, waiting["token"]))
    for about, status, token in late:
        data = {"token": token, "kind": "live", "about": about, "title": "", "began": 1}
        call(ana, "post", f"{CLOUD}/claim/", {**data, "levels": ""}, status)
    assert cloud.used_ms(User.objects.get()) == 90_000


def test_not_more_than_a_recording_of_that_length_is(ana):
    much = {"id": str(uuid.uuid4()), "size": 100 * 1024 * 1024, "ms": 60_000}
    call(ana, "post", f"{CLOUD}/", much, 400)


def test_nobody_gets_at_someone_elses_by_its_id(ana):
    key = keep(ana, "s1")
    dodi = with_sound("dodi")
    keep(dodi, "s9", key=key, status=400)
    assert Kept.objects.get().owner.email == "ana@example.com"


def full(client: APIClient, about: str, pieces: list[str], status: int = 200) -> Any:
    data = {"kind": "live", "about": about, "pieces": pieces}
    return call(client, "post", f"{SOUND}/shares/full/", data, status)


def test_others_hear_a_full_session_from_beginning_to_end(ana, budi):
    session, creation = made_live(ana)
    share(ana, session)
    excerpts = Share.objects.get().file.name
    first, second = keep(ana, session), keep(ana, session, began=200_000, ms=30_000)
    full(ana, session, [first, str(uuid.uuid4())], 400)
    kept = full(ana, session, [second, first])
    assert (kept["heard"], kept["ms"]) == ("full", 90_000)
    assert not default_storage.exists(excerpts)
    # What's recorded after stays theirs until they share it as well.
    keep(ana, session, began=900_000)
    (sound,) = heard(budi, creation)
    assert (sound["heard"], sound["ms"]) == ("full", 90_000)
    assert [(one["at"], one["began"], one["ms"]) for one in sound["parts"]] == [
        (0, 1_000, 60_000),
        (0, 200_000, 30_000),
    ]
    assert len({one["file"] for one in sound["parts"]}) == 2
    assert len(base64.b64decode(sound["levels"])) == 180
    path = "/" + sound["parts"][1]["url"].split("/", 3)[3]
    assert b"".join(budi.get(path).streaming_content) == M4A
    assert call(budi, "get", f"{FEED}/{creation}/")["has_sound"] is True

    # Back to excerpts: the whole one stays in the cloud, for its maker.
    share(ana, session)
    assert heard(budi, creation)[0]["heard"] == "excerpts"
    assert Kept.objects.count() == 3
    full(ana, session, [first])
    call(ana, "delete", f"{CLOUD}/live/{session}/", status=204)
    assert heard(budi, creation) == []


def test_one_stretch_is_thrown_away_and_the_rest_stays(ana, budi):
    session, creation = made_live(ana)
    first, second = keep(ana, session), keep(ana, session, began=200_000, ms=30_000)
    full(ana, session, [first, second])
    here = f"{CLOUD}/live/{session}/"
    call(budi, "delete", f"{here}?piece={first}", status=204)
    call(ana, "delete", f"{CLOUD}/live/other/?piece={first}", status=204)
    assert Kept.objects.count() == 2
    call(ana, "delete", f"{here}?piece=x", status=400)

    file = Kept.objects.get(pk=first).file.name
    call(ana, "delete", f"{here}?piece={first}", status=204)
    call(ana, "delete", f"{here}?piece={first}", status=204)  # the answer didn't arrive
    assert not default_storage.exists(file)
    (sound,) = heard(budi, creation)
    assert (sound["ms"], [one["began"] for one in sound["parts"]]) == (30_000, [200_000])
    assert Share.objects.get().ms == 30_000
    # The last one: there's nothing to hear any more.
    call(ana, "delete", f"{here}?piece={second}", status=204)
    assert heard(budi, creation) == []
    assert not Share.objects.exists()


def test_a_full_session_waits_for_what_it_belongs_to(ana, budi):
    going, creation = made_live(ana, end="")
    key = keep(ana, going)
    full(ana, going, [key], 404)
    call(ana, "post", f"/api/v1/live/{going}/finish/")
    full(ana, going, [key])
    Membership.objects.update(sound_until=timezone.now() - dt.timedelta(hours=1))
    full(ana, going, [key], 402)
    assert len(heard(budi, creation)) == 1  # what's shared stays shared


def test_gone_with_the_account(ana):
    session, _creation = made_live(ana)
    full(ana, session, [keep(ana, session)])
    file = Kept.objects.get().file.name
    call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not Kept.objects.exists()
    assert not default_storage.exists(file)
