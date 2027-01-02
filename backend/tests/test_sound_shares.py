"""What others hear of how something was made: excerpts, as its maker chose."""

import base64
from typing import Any

import pytest
from django.core.files.storage import default_storage
from rest_framework.test import APIClient

from apps.sound.models import Share, ShareUse
from tests.test_feed import FEED, call, client_for
from tests.test_journal import SHOWN_AS, bring_page, show
from tests.test_sound import M4A, SOUND, put

PARTS = [{"at": 0, "began": 1_000, "ms": 15_000}, {"at": 15_000, "began": 90_000, "ms": 9_000}]


@pytest.fixture
def ana(transactional_db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(transactional_db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def made_live(client: APIClient, end: str = "finish") -> tuple[str, str]:
    """The session, and what came of it."""
    session = call(
        client, "post", "/api/v1/live/", {"name": "Tuesday", "visibility": "public"}, 201
    )
    if end:
        call(client, "post", f"/api/v1/live/{session['id']}/{end}/")
    return session["id"], session["creation_id"]


def share(client: APIClient, about: str, kind: str = "live", status: int = 200, **more: Any) -> Any:
    sent = call(client, "post", f"{SOUND}/shares/", {"size": len(M4A)}, 201)
    assert put(sent["url"]) == 200
    levels = base64.b64encode(b"\x09" * 48).decode()
    data = {"token": sent["token"], "kind": kind, "about": about, "parts": PARTS, "levels": levels}
    return call(client, "post", f"{SOUND}/shares/kept/", {**data, **more}, status)


def heard(client: APIClient, creation: str, status: int = 200) -> Any:
    answer = call(client, "get", f"{SOUND}/heard/{creation}/", status=status)
    return answer["sounds"] if status == 200 else None


def test_others_hear_what_was_shared_until_its_taken_back(ana, budi):
    session, creation = made_live(ana)
    assert heard(budi, creation) == []
    assert call(budi, "get", f"{FEED}/{creation}/")["has_sound"] is False
    kept = share(ana, session)
    assert kept.pop("changed_at")
    assert kept == {
        "kind": "live",
        "about": session,
        "heard": "excerpts",
        "ms": 24_000,
        "creation": creation,
        "title": "Tuesday",
    }
    (sound,) = heard(budi, creation)
    assert (sound["page"], sound["ms"], len(base64.b64decode(sound["levels"]))) == (0, 24_000, 48)
    assert [{key: part[key] for key in PARTS[0]} for part in sound["parts"]] == PARTS
    assert len({part["file"] for part in sound["parts"]}) == 1
    path = "/" + sound["parts"][0]["url"].split("/", 3)[3]
    assert b"".join(budi.get(path).streaming_content) == M4A
    assert [one["has_sound"] for one in call(budi, "get", f"{FEED}/")["results"]] == [True]

    # Chosen anew: the file from before is gone.
    before = Share.objects.get().file.name
    share(ana, session, parts=PARTS[:1])
    assert not default_storage.exists(before)
    assert len(heard(budi, creation)[0]["parts"]) == 1

    file = Share.objects.get().file.name
    call(budi, "delete", f"{SOUND}/shares/live/{session}/", status=204)
    assert len(heard(budi, creation)) == 1  # it isn't theirs
    call(ana, "delete", f"{SOUND}/shares/live/{session}/", status=204)
    call(ana, "delete", f"{SOUND}/shares/live/{session}/", status=204)
    assert heard(budi, creation) == []
    assert not default_storage.exists(file)


def test_only_with_what_others_may_open(ana, budi):
    going, creation = made_live(ana, end="")
    share(ana, going, status=404)  # while it's live nobody hears it
    call(ana, "post", f"/api/v1/live/{going}/finish/")
    share(budi, going, status=404)
    share(ana, "nonsense", status=404)
    share(ana, "nonsense", kind="page", status=404)
    share(ana, going)
    call(ana, "patch", f"/api/v1/collection/items/{creation}/", {"visibility": "private"})
    heard(budi, creation, status=404)
    assert len(heard(ana, creation)) == 1


def test_a_page_of_a_journal_has_its_own(ana, budi):
    share(ana, "p1", kind="page", status=404)
    more = [{"page": "p2", "photo": "shown_p1_b"}]
    kept = show(ana, public=True, more=more)
    bring_page(ana)
    bring_page(ana, "shown_p1_b")
    share(ana, "p2", kind="page")
    assert [one["page"] for one in heard(budi, SHOWN_AS)] == [1]
    share(ana, "p1", kind="page")
    assert [one["page"] for one in heard(budi, SHOWN_AS)] == [0, 1]
    # Not in the post any more, and its sound goes along.
    show(ana, kept["revision"], public=True, more=[])
    assert [one["page"] for one in heard(budi, SHOWN_AS)] == [0]
    assert Share.objects.count() == 1


def test_a_few_creations_a_month_without_pro(ana, settings):
    settings.PRO_ON_SALE = True
    sessions = [made_live(ana)[0] for _ in range(3)]
    for session in sessions[:2]:
        share(ana, session)
    share(ana, sessions[2], status=402)
    share(ana, sessions[0])  # changed: that's not another one
    call(ana, "delete", f"{SOUND}/shares/live/{sessions[0]}/", status=204)
    share(ana, sessions[2], status=402)
    mine = call(ana, "get", f"{SOUND}/shares/")
    assert (mine["limit"], mine["used"], mine["next"]) == (2, 2, None)
    assert mine["counted"] == [sessions[1], sessions[0]]
    assert [one["about"] for one in mine["shares"]] == [sessions[1]]
    settings.PRO_ON_SALE = False
    share(ana, sessions[2])
    mine = call(ana, "get", f"{SOUND}/shares/")
    assert (mine["limit"], mine["counted"]) == (None, [])


def test_the_pages_of_one_post_are_one_creation(ana, settings):
    settings.PRO_ON_SALE = True
    show(ana, public=True, more=[{"page": "p2", "photo": "shown_p1_b"}])
    bring_page(ana)
    bring_page(ana, "shown_p1_b")
    share(ana, "p2", kind="page")
    share(ana, made_live(ana)[0])
    mine = call(ana, "get", f"{SOUND}/shares/")
    assert mine["used"] == 2
    assert {"p1", "p2"} < set(mine["counted"])
    share(ana, "p1", kind="page")
    share(ana, made_live(ana)[0], status=402)


def test_hundreds_of_them_come_in_parts(ana, monkeypatch):
    from apps.sound.api.v1 import views

    monkeypatch.setattr(views, "SHARES_A_PAGE", 2)
    sessions = [made_live(ana)[0] for _ in range(3)]
    for session in sessions:
        share(ana, session)
    first = call(ana, "get", f"{SOUND}/shares/")
    rest = call(ana, "get", f"{SOUND}/shares/?after={first['next']}")
    found = [one["about"] for one in first["shares"] + rest["shares"]]
    assert (found, rest["next"]) == (sessions[::-1], None)
    call(ana, "get", f"{SOUND}/shares/?after=x", status=400)


@pytest.mark.parametrize(
    "wrong",
    [
        {"parts": []},
        {"parts": PARTS[::-1]},
        {"parts": [{"at": 0, "began": 1, "ms": 17 * 60_000}]},
        {"parts": [{"at": at * 100, "began": at, "ms": 100} for at in range(61)]},
        {"token": "made up"},
        {"levels": "!"},
        {"kind": "passing"},
    ],
)
def test_what_cant_be_shared(ana, wrong):
    session, _creation = made_live(ana)
    share(ana, session, status=400, **wrong)
    assert not Share.objects.exists()
    assert not ShareUse.objects.exists()


def test_it_goes_with_the_account(ana):
    from tests.test_auth_flow import PASSWORD

    share(ana, made_live(ana)[0])
    file = Share.objects.get().file.name
    call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not Share.objects.exists()
    assert not default_storage.exists(file)


def test_its_in_the_download_of_ones_data(ana):
    share(ana, made_live(ana)[0])
    part = call(ana, "get", "/api/v1/export/?after=sounds.")
    ((name, seconds, path, _when),) = part["rows"]
    assert (name, seconds) == ("Tuesday", "24")
    assert [one["path"] for one in part["files"]] == [path]
    assert path.endswith(".m4a")
