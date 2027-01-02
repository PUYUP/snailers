"""The washi pack a creation wears: chosen by its maker, seen by everyone."""

import pytest
from rest_framework.test import APIClient

from tests.test_feed import COLLECTION, FEED, call, client_for

LIVE = "/api/v1/live"
ITEMS = f"{COLLECTION}/items/"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def test_a_creation_keeps_its_pack_and_others_see_it(ana, budi):
    data = {"kind": "creation", "name": "Page", "visibility": "public", "pack": "sakura"}
    made = call(ana, "post", ITEMS, data, 201)
    assert made["pack"] == "sakura"
    assert [one["pack"] for one in call(budi, "get", f"{FEED}/")["results"]] == ["sakura"]

    changed = call(ana, "patch", f"{ITEMS}{made['id']}/", {"pack": "17-august"})
    assert changed["pack"] == "17-august"
    assert call(budi, "get", f"{FEED}/{made['id']}/")["pack"] == "17-august"
    history = call(ana, "get", f"{ITEMS}{made['id']}/history/")["results"]
    [event] = [event for event in history if event["type"] == "updated"]
    assert event["payload"]["changes"] == {"pack": {"old": "sakura", "new": "17-august"}}


def test_without_one_it_is_the_everyday_pack(ana):
    made = call(ana, "post", ITEMS, {"kind": "creation", "name": "Page"}, 201)
    assert made["pack"] == ""
    changed = call(ana, "patch", f"{ITEMS}{made['id']}/", {"pack": "batik"})
    assert changed["pack"] == "batik"
    assert call(ana, "patch", f"{ITEMS}{made['id']}/", {"pack": ""})["pack"] == ""


def test_only_creations_wear_one(ana):
    call(ana, "post", ITEMS, {"kind": "durable", "name": "Pen", "pack": "batik"}, 400)
    pen = call(ana, "post", ITEMS, {"kind": "durable", "name": "Pen"}, 201)
    call(ana, "patch", f"{ITEMS}{pen['id']}/", {"pack": "batik"}, 400)
    odd = {"kind": "creation", "name": "Page", "pack": "<b>odd</b>"}
    call(ana, "post", ITEMS, odd, 400)


def test_a_live_session_wears_the_pack_of_its_creation(ana, budi):
    session = call(
        ana, "post", f"{LIVE}/", {"name": "Page", "visibility": "public", "pack": "eid"}, 201
    )
    assert session["pack"] == "eid"
    assert [one["pack"] for one in call(budi, "get", f"{LIVE}/?state=now")] == ["eid"]
