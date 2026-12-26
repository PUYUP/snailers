"""What a journal book of a month or a year is made of."""

import pytest
from django.db import connection
from django.test.utils import CaptureQueriesContext
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.live.models import LiveUpdate
from tests.test_feed import COLLECTION, call, client_for
from tests.test_stats import buy, item, page, session, use

BOOK = "/api/v1/stats/book/"
MARCH = f"{BOOK}?start=2026-03-01&end=2026-03-31"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


def test_everything_finished_in_those_days_oldest_first(ana):
    page(ana, "February", "2026-02-28T10:00:00Z")
    page(ana, "Second", "2026-03-20T10:00:00Z", description="A story", pack="sakura")
    first = page(ana, "First", "2026-03-02T10:00:00Z", minutes_spent=90)
    call(ana, "patch", f"{COLLECTION}/items/{first['id']}/", {"visibility": "private"})
    page(ana, "April", "2026-04-01T10:00:00Z")

    [one, two] = call(ana, "get", MARCH)
    assert (one["name"], one["private"], one["minutes"]) == ("First", True, 90)
    assert (two["name"], two["private"], two["pack"]) == ("Second", False, "sakura")
    assert two["description"] == "A story"
    assert (two["made_live"], two["moments"], two["photos"]) == (False, [], [])


def test_days_are_their_own_and_a_year_at_most(ana):
    page(ana, "Late", "2026-02-28T20:00:00Z")
    assert call(ana, "get", MARCH) == []
    assert len(call(ana, "get", f"{MARCH}&utc_offset=420")) == 1
    assert len(call(ana, "get", f"{BOOK}?start=2026-01-01&end=2026-12-31")) == 1
    call(ana, "get", f"{BOOK}?start=2025-01-01&end=2026-12-31", status=400)
    call(ana, "get", BOOK, status=400)


def test_what_it_was_made_with_each_once_and_never_a_price(ana):
    made = page(ana, "Page", "2026-03-02T10:00:00Z")
    pen = item(ana, "durable", "Pen")
    fern = item(ana, "consumable", "Fern")
    buy(ana, fern, "2026-03-01", "12345", units=9, place="Paper shop")
    use(ana, made, pen, "2026-03-02T09:00:00Z", None)
    use(ana, made, fern, "2026-03-02T09:10:00Z", 2)
    use(ana, made, fern, "2026-03-02T09:20:00Z", 3)
    back = use(ana, made, fern, "2026-03-02T09:30:00Z", 1)
    call(ana, "post", f"{COLLECTION}/usages/{back['id']}/reverse/", {})

    book = call(ana, "get", MARCH)
    [one] = book
    assert [(u["item"]["name"], u["quantity"]) for u in one["made_with"]] == [
        ("Fern", 5),
        ("Pen", None),
    ]
    assert "12345" not in str(book)
    assert "Paper shop" not in str(book)


def test_a_live_one_has_its_moments(ana):
    made = page(ana, "Page", "2026-03-02T10:00:00Z")
    session(made, "2026-03-02T09:00:00+00:00", 20, 45)
    [one] = call(ana, "get", MARCH)
    assert (one["made_live"], one["minutes"]) == (True, 45)
    assert [(m["note"], m["image"]) for m in one["moments"]] == [("x", None)]


def test_only_my_own_and_the_same_number_of_queries(ana):
    budi = client_for("budi@example.com", "budi", name="Budi")
    page(budi, "Not mine", "2026-03-02T10:00:00Z")
    fern = item(ana, "consumable", "Fern")
    buy(ana, fern, None, None, units=99)

    def queries() -> int:
        with CaptureQueriesContext(connection) as asked:
            call(ana, "get", MARCH)
        return len(asked)

    def make(name: str) -> None:
        made = page(ana, name, "2026-03-02T10:00:00Z")
        use(ana, made, fern, "2026-03-02T09:10:00Z", 1)
        session(made, "2026-03-02T09:00:00+00:00", 20, 45)

    make("One")
    before = queries()
    for name in ("Two", "Three", "Four"):
        make(name)
    assert queries() == before
    assert len(call(ana, "get", MARCH)) == 4
    assert Item.objects.count() == 6
    assert LiveUpdate.objects.count() == 4
