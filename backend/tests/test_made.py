"""What people made themselves, on their profiles."""

from typing import Any

import pytest
from django.utils import timezone
from rest_framework.test import APIClient

from apps.feed import services as feed
from apps.feed.models import Report
from apps.journal.models import Made, Picture, Stamp, Sticker, Washi
from apps.users.models import User
from tests.test_feed import FEED, call, client_for
from tests.test_journal import JOURNAL, bring, keep, png

pytestmark = pytest.mark.django_db

MADE = f"{JOURNAL}/made/"


def add(client: APIClient, entity: str, key: str, base: int = 0, **data: Any) -> dict[str, Any]:
    return keep(client, {"kind": entity, "key": key, "base": base, "data": data})[0]


def show(client: APIClient, kind: str, key: str, status: int = 204, *, usable: bool = False) -> Any:
    return call(client, "put", MADE, {"kind": kind, "key": key, "usable": usable}, status)


def seen(client: APIClient, handle: str = "ana") -> list[dict[str, Any]]:
    things: list[dict[str, Any]] = call(client, "get", f"{MADE}?handle={handle}")["things"]
    return things


def count(client: APIClient, handle: str = "ana") -> int:
    number: int = call(client, "get", f"{FEED}/authors/{handle}/")["made"]
    return number


@pytest.fixture
def ana() -> APIClient:
    client = client_for("ana@example.com", "ana")
    for name in ("cat", "post_1", "stamp_1"):
        assert bring(client, name, png()) == 204
    add(client, "sticker", "cat", ratio=1.5)
    add(client, "sticker", "post_1", ratio=0.8)
    add(client, "stamp", "stamp_1")
    add(
        client,
        "washi",
        "own_1",
        color=0xFFAA8855,
        pictures=["cat", "drawn/a"],
        size=9.5,
        gap=2.0,
        lay="up",
    )
    return client


@pytest.fixture
def budi() -> APIClient:
    return client_for("budi@example.com", "budi")


def test_nothing_is_seen_until_it_is_shown(ana: APIClient, budi: APIClient) -> None:
    assert seen(budi) == []
    assert count(budi) == 0
    show(ana, "sticker", "cat")
    show(ana, "postage", "post_1")
    show(ana, "stamp", "stamp_1")
    show(ana, "washi", "own_1", usable=True)
    washi, stamp, postage, sticker = seen(budi)
    assert [one["kind"] for one in (washi, stamp, postage, sticker)] == [
        "washi",
        "stamp",
        "postage",
        "sticker",
    ]
    assert sticker["look"]["ratio"] == 1.5
    assert washi["look"]["pictures"] == ["cat", "drawn/a"]
    assert [one["name"] for one in washi["pictures"]] == ["cat"]  # the other is the app's
    assert (washi["usable"], sticker["usable"]) == (True, False)
    assert washi["times"] is None  # only its maker knows
    assert count(budi) == 4
    assert len(call(ana, "get", MADE)["things"]) == 4


def throw_away(client: APIClient, model: Any, key: str) -> None:
    revision = model.objects.get(key=key).revision
    kind = model.__name__.lower()
    keep(client, {"kind": kind, "key": key, "base": revision, "removed": True})


def test_what_changes_is_changed_there_too(ana: APIClient, budi: APIClient) -> None:
    show(ana, "washi", "own_1")
    base = Washi.objects.get().revision
    add(
        ana,
        "washi",
        "own_1",
        base=base,
        color=0xFF112233,
        pictures=["cat"],
        size=5.0,
        gap=1.0,
        lay="up",
    )
    [washi] = seen(budi)
    assert washi["look"]["size"] == 5.0


def test_what_isnt_there_cant_be_shown(ana: APIClient, budi: APIClient) -> None:
    show(ana, "sticker", "nothing", 400)
    add(ana, "sticker", "late", ratio=1.0)  # its picture is still to come
    show(ana, "sticker", "late", 400)
    show(budi, "sticker", "cat", 400)  # nobody else's


def test_taking(ana: APIClient, budi: APIClient) -> None:
    show(ana, "sticker", "cat")
    [cat] = seen(budi)
    take = f"{MADE}{cat['id']}/take/"
    call(budi, "post", take, {"key": "s1_took"}, 400)  # only to look at
    show(ana, "sticker", "cat", usable=True)
    call(budi, "post", take, {"key": "s1"}, 400)
    call(budi, "post", take, {"key": "s1_took"}, 204)
    call(budi, "post", take, {"key": "s2_took"}, 204)  # again, after throwing it away
    call(ana, "post", take, {"key": "s1_took"}, 400)  # one's own
    assert seen(budi)[0]["taken"]
    assert call(ana, "get", MADE)["things"][0]["times"] == 1
    assert call(budi, "get", f"{MADE}taken/") == {"things": [{"key": "s2_took", "handle": "ana"}]}


def test_what_someone_took_isnt_theirs_to_show(budi: APIClient) -> None:
    assert bring(budi, "s1_took", png()) == 204
    add(budi, "sticker", "s1_took", ratio=1.0)
    show(budi, "sticker", "s1_took", 400)
    add(budi, "washi", "own_2", color=0xFFAA8855, pictures=["s1_took"], size=9.5, gap=2.0, lay="up")
    show(budi, "washi", "own_2", 400, usable=True)
    show(budi, "washi", "own_2")


def test_no_longer(ana: APIClient, budi: APIClient) -> None:
    show(ana, "sticker", "cat", usable=True)
    show(ana, "stamp", "stamp_1")
    stamp, cat = seen(budi)
    call(budi, "post", f"{MADE}{cat['id']}/take/", {"key": "s1_took"}, 204)
    call(budi, "delete", f"{MADE}{cat['id']}/", None, 404)
    call(ana, "delete", f"{MADE}{cat['id']}/", None, 204)
    assert [one["id"] for one in seen(budi)] == [stamp["id"]]
    assert call(budi, "get", f"{MADE}taken/")["things"]  # who took it still knows whose it is
    throw_away(ana, Stamp, "stamp_1")
    assert seen(budi) == []
    assert count(budi) == 0
    # By what its maker's app calls it, for a phone that doesn't know the rest right now.
    show(ana, "washi", "own_1")
    for _ in range(2):  # also when it's told twice
        call(ana, "put", MADE, {"kind": "washi", "key": "own_1", "usable": None}, 204)
    assert seen(budi) == []


def test_not_for_someone_blocked(ana: APIClient, budi: APIClient) -> None:
    show(ana, "sticker", "cat", usable=True)
    [cat] = seen(budi)
    call(ana, "post", f"{FEED}/authors/budi/block/", None, 204)
    assert seen(budi) == []
    call(budi, "post", f"{MADE}{cat['id']}/take/", {"key": "s1_took"}, 404)


def test_reporting(ana: APIClient, budi: APIClient) -> None:
    show(ana, "sticker", "cat")
    show(ana, "stamp", "stamp_1")
    _stamp, cat = seen(budi)
    report = f"{MADE}{cat['id']}/report/"
    call(ana, "post", report, {"reason": "spam"}, 400)
    call(budi, "post", report, {"reason": "spam"}, 204)
    assert len(seen(budi)) == 1  # who reported it doesn't see it any more
    assert len(seen(ana)) == 2
    [sent] = call(budi, "get", f"{FEED}/reports/")["results"]
    assert (sent["about"], sent["subject"]) == ("made", "Stickers")
    moderator = User.objects.create_superuser("mod@example.com", "pw")
    feed.act_on(list(Report.objects.all()), moderator)
    assert User.objects.get(email="ana@example.com").is_active
    assert Made.objects.get(key="cat").taken_down_at
    assert len(seen(ana)) == 1
    show(ana, "sticker", "cat", 400)
    [sent] = call(budi, "get", f"{FEED}/reports/")["results"]
    assert sent["state"] != "open"


def test_moderators_see_it(ana: APIClient, budi: APIClient, admin_client: Any) -> None:
    show(ana, "washi", "own_1")
    [washi] = seen(budi)
    call(budi, "post", f"{MADE}{washi['id']}/report/", {"reason": "spam"}, 204)
    one = Report.objects.get()
    for page in ("", f"{one.pk}/change/"):
        found = admin_client.get(f"/admin/feed/report/{page}")
        assert found.status_code == 200
        assert b"Washi" in found.content


def test_followers_of_a_hashtag(ana: APIClient, budi: APIClient) -> None:
    assert call(ana, "get", f"{FEED}/tags/washi/")["followers"] == 0
    assert call(ana, "post", f"{FEED}/tags/washi/follow/", None, 200)["followers"] == 1
    assert call(budi, "post", f"{FEED}/tags/washi/follow/", None, 200)["followers"] == 2
    call(ana, "delete", f"{FEED}/tags/washi/follow/", None, 204)
    assert call(ana, "get", f"{FEED}/tags/washi/")["followers"] == 1


def test_hundreds_come_page_by_page(ana: APIClient, budi: APIClient) -> None:
    owner = User.objects.get(email="ana@example.com")
    for name, kind in (("cat", "sticker"), ("post_1", "postage"), ("own_1", "washi")):
        show(ana, kind, name)
    row = Picture.objects.get(owner=owner, key="cat")
    keys = [f"s{number}" for number in range(100)]
    Picture.objects.bulk_create(
        Picture(owner=owner, key=key, revision=1, file=row.file, size=row.size, width=1, height=1)
        for key in keys
    )
    Sticker.objects.bulk_create(Sticker(owner=owner, key=key, revision=1, ratio=1) for key in keys)
    Made.objects.bulk_create(
        Made(owner=owner, kind="sticker", key=key, shown_at=timezone.now()) for key in keys
    )
    page = call(budi, "get", f"{MADE}?handle=ana&kind=sticker")
    assert {one["kind"]: one["count"] for one in page["counts"]} == {
        "sticker": 101,
        "postage": 1,
        "washi": 1,
    }
    found = [one["key"] for one in page["things"]]
    assert len(found) == 30
    while page["next"]:
        page = call(budi, "get", page["next"])
        found += [one["key"] for one in page["things"]]
    assert sorted(found) == sorted([*keys, "cat"])
    assert [one["key"] for one in call(ana, "get", f"{MADE}?kind=washi")["things"]] == ["own_1"]
    assert len(call(ana, "get", f"{MADE}shown/")["things"]) == 103
    assert call(budi, "get", f"{MADE}shown/") == {"things": []}
