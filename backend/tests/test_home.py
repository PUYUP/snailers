"""The home page's one request: a peek into each part of the app."""

import pytest
from django.core.cache import cache
from django.db import connection
from django.test.utils import CaptureQueriesContext
from rest_framework.test import APIClient

from apps.collection.models import Item
from tests.device import uploaded
from tests.test_feed import COLLECTION, call, client_for, creation, png

HOME = "/api/v1/home/?module=journaling"
LIVE = "/api/v1/live"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def add(client: APIClient, kind: str, name: str, photo: bool = True, **extra) -> dict:
    item = call(client, "post", f"{COLLECTION}/items/", {"kind": kind, "name": name, **extra}, 201)
    if photo:
        take_photo(client, item)
    return item


def take_photo(client: APIClient, item: dict) -> None:
    response = client.post(
        f"{COLLECTION}/items/{item['id']}/photos/",
        {"photo": uploaded(client, png())},
        format="json",
    )
    assert response.status_code == 201, response.content


@pytest.mark.django_db
def test_home_counts_what_i_have_and_shows_the_newest_photos(ana, budi):
    empty = call(ana, "get", HOME)
    assert empty == {
        "materials": {"count": 0, "photos": []},
        "tools": {"count": 0, "photos": []},
        "creations": {"count": 0, "photos": []},
        "feed_photos": [],
        "live": 0,
        "live_now": [],
        "replay": [],
        "been_live": False,
        "stats": {
            "minutes": 0,
            "spent": "0.00",
            "currency": "",
            "creations": 0,
            "favourites": [],
        },
    }

    for i in range(4):
        add(ana, "consumable", f"Washi {i}")
    add(ana, "consumable", "No photo", photo=False)
    add(ana, "consumable", "Wanted", status="wanted")
    add(ana, "durable", "Pen")
    archived = add(ana, "durable", "Old pen")
    call(ana, "patch", f"{COLLECTION}/items/{archived['id']}/", {"archived": True})
    add(budi, "durable", "Not mine")
    take_photo(ana, creation(ana, "Diary", visibility="private"))

    home = call(ana, "get", HOME)
    assert (home["materials"]["count"], len(home["materials"]["photos"])) == (5, 3)
    assert (home["tools"]["count"], len(home["tools"]["photos"])) == (1, 1)
    assert (home["creations"]["count"], len(home["creations"]["photos"])) == (1, 1)
    assert home["feed_photos"] == []  # private

    newest = Item.objects.get(name="Washi 3").photos.get()
    [first, *_] = home["materials"]["photos"]
    listed = call(ana, "get", f"{COLLECTION}/items/?q=Washi 3")["results"]
    assert first == listed[0]["cover_photo"]
    assert newest.thumbnail


@pytest.mark.django_db
def test_home_shows_the_feed_without_sensitive_ones_and_who_is_live(ana, budi):
    take_photo(ana, creation(ana, "Page"))
    take_photo(ana, creation(ana, "Blurred", sensitive=True))
    call(ana, "post", f"{LIVE}/", {"name": "Now", "visibility": "public"}, 201)
    home = call(budi, "get", HOME)
    assert (len(home["feed_photos"]), home["live"], home["been_live"]) == (1, 1, False)
    assert call(ana, "get", HOME)["been_live"] is True
    assert home["creations"]["count"] == 0

    call(budi, "post", "/api/v1/feed/authors/ana/block/", status=204)
    home = call(budi, "get", HOME)
    assert (home["feed_photos"], home["live"]) == ([], 0)


@pytest.mark.django_db
def test_home_is_of_one_hobby_and_needs_signing_in(ana):
    add(ana, "durable", "Pen")
    assert call(ana, "get", "/api/v1/home/?module=fishing")["tools"]["count"] == 0
    assert call(ana, "get", "/api/v1/home/")["tools"]["count"] == 1
    call(ana, "get", "/api/v1/home/?module=nope", status=400)
    assert APIClient().get(HOME).status_code == 401


@pytest.mark.django_db
def test_home_takes_the_same_queries_however_much_there_is(ana):
    def count() -> int:
        cache.clear()
        with CaptureQueriesContext(connection) as queries:
            call(ana, "get", HOME)
        return len(queries)

    for kind in ("consumable", "durable"):
        add(ana, kind, "One")
    take_photo(ana, creation(ana, "Page"))
    before = count()
    for i in range(3):
        add(ana, "consumable", f"More {i}")
        take_photo(ana, creation(ana, f"Page {i}"))
    assert count() == before <= 21
