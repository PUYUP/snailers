"""What a hobby adds up to: time, money, creations and favourites over a period."""

import datetime as dt

import pytest
from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.utils import timezone
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.live.models import LiveSession, LiveUpdate
from apps.pro.models import Membership
from apps.users.models import User
from tests.test_feed import COLLECTION, FEED, call, client_for

STATS = "/api/v1/stats/"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


def item(client: APIClient, kind: str, name: str, **extra) -> dict:
    return call(client, "post", f"{COLLECTION}/items/", {"kind": kind, "name": name, **extra}, 201)


def page(client: APIClient, name: str, at: str, **extra) -> dict:
    return item(client, "creation", name, occurred_at=at, visibility="public", **extra)


def buy(client: APIClient, thing: dict, on: str | None, price: str | None, **extra) -> dict:
    data = {"acquired_on": on, "unit_price": price, "currency": "IDR", "units": 1, **extra}
    return call(client, "post", f"{COLLECTION}/items/{thing['id']}/lots/", data, 201)


def use(client: APIClient, creation: dict, material: dict, at: str, quantity: int | None) -> dict:
    data = {"creation": creation["id"], "material": material["id"], "occurred_at": at}
    if quantity:
        data |= {"quantity": quantity, "part": material["parts"][0]["id"]}
    return call(client, "post", f"{COLLECTION}/usages/", data, 201)


def session(creation: dict, start: str, *after: int) -> None:
    """Live from `start`, with a photo or note after so many minutes; ended at the last."""
    began = dt.datetime.fromisoformat(start)
    made = Item.objects.get(pk=creation["id"])
    live = LiveSession.objects.create(
        owner=made.owner, creation=made, ended_at=began + dt.timedelta(minutes=after[-1])
    )
    LiveSession.objects.filter(pk=live.pk).update(started_at=began)
    for minutes in after[:-1]:
        note = LiveUpdate.objects.create(session=live, note="x")
        at = began + dt.timedelta(minutes=minutes)
        LiveUpdate.objects.filter(pk=note.pk).update(created_at=at)
    live.refresh_from_db()
    LiveSession.objects.filter(pk=live.pk).update(minutes=live.active_minutes())


def test_nothing_yet(ana):
    stats = call(ana, "get", STATS)
    assert (stats["minutes"], stats["spent"], stats["creations"]) == (0, "0.00", 0)
    assert stats["minutes_before"] is None
    assert len(stats["buckets"]) == 1
    assert stats["cost_per_creation"] is None


def test_time_is_what_was_really_spent(ana):
    made = page(ana, "Page", "2026-03-02T10:00:00Z")
    session(made, "2026-03-02T09:00:00+00:00", 20, 45)
    # Left open overnight: 10 minutes, then a pause that counts for 30.
    session(page(ana, "Night", "2026-03-03T10:00:00Z"), "2026-03-03T22:00:00+00:00", 10, 600)
    stats = call(ana, "get", STATS)
    assert (stats["minutes"], stats["timed"], stats["longest"]) == (85, 2, 45)


def test_time_written_down_counts_and_wins_over_what_was_measured(ana):
    plain = page(ana, "Plain", "2026-03-02T10:00:00Z", minutes_spent=90)
    assert (plain["minutes_spent"], plain["live_minutes"]) == (90, 0)
    live = page(ana, "Live", "2026-04-02T10:00:00Z")
    session(live, "2026-04-02T09:00:00+00:00", 20)
    url = f"{COLLECTION}/items/{live['id']}/"
    assert call(ana, "get", url)["live_minutes"] == 20
    assert call(ana, "get", STATS)["minutes"] == 110

    call(ana, "patch", url, {"minutes_spent": 45})
    stats = call(ana, "get", STATS)
    assert (stats["minutes"], stats["timed"], stats["longest"]) == (135, 2, 90)
    assert call(ana, "get", f"{STATS}?start=2026-04-01&end=2026-04-30")["minutes"] == 45
    [event] = [e for e in call(ana, "get", f"{url}history/")["results"] if e["type"] == "updated"]
    assert event["payload"]["changes"] == {"minutes_spent": {"old": 0, "new": 45}}

    call(ana, "patch", url, {"minutes_spent": 0})  # back to what was measured
    assert call(ana, "get", STATS)["minutes"] == 110


def test_only_creations_take_time(ana):
    data = {"kind": "durable", "name": "Pen", "minutes_spent": 5}
    call(ana, "post", f"{COLLECTION}/items/", data, 400)
    pen = item(ana, "durable", "Pen")
    call(ana, "patch", f"{COLLECTION}/items/{pen['id']}/", {"minutes_spent": 5}, 400)
    made = page(ana, "Page", "2026-03-02T10:00:00Z")
    call(ana, "patch", f"{COLLECTION}/items/{made['id']}/", {"minutes_spent": -1}, 400)


def test_how_often_an_item_is_used_each_month(ana):
    washi = item(ana, "consumable", "Washi")
    buy(ana, washi, "2026-01-01", "100", units=50)
    url = f"{COLLECTION}/items/{washi['id']}/use/"
    assert call(ana, "get", url) == []

    now = timezone.now()
    made = page(ana, "Page", now.isoformat())
    for _ in range(2):
        use(ana, made, washi, now.isoformat(), 1)
    back = use(ana, made, washi, now.isoformat(), 1)
    call(ana, "post", f"{COLLECTION}/usages/{back['id']}/reverse/", {})
    months = call(ana, "get", url)
    assert [m["times"] for m in months] == [0, 0, 0, 0, 0, 2]
    assert months[-1]["month"] == now.date().replace(day=1).isoformat()

    long_ago = now - dt.timedelta(days=5 * 365)
    use(ana, made, washi, long_ago.isoformat(), 1)
    assert len(call(ana, "get", url)) == 24
    budi = client_for("budi@example.com", "budi")
    call(budi, "get", url, status=404)


def test_months_are_the_persons_own(ana):
    pen = item(ana, "durable", "Pen")
    # The last evening of the month in UTC is the next month in Jakarta.
    first = timezone.now().replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    at = (first - dt.timedelta(hours=2)).isoformat()
    use(ana, page(ana, "Page", at), pen, at, None)
    url = f"{COLLECTION}/items/{pen['id']}/use/"
    before = (first - dt.timedelta(days=1)).replace(day=1)

    def used(query: str = "") -> list[int]:
        times = {m["month"]: m["times"] for m in call(ana, "get", url + query)}
        return [times[day.date().isoformat()] for day in (before, first)]

    assert used() == [1, 0]
    assert used("?utc_offset=420") == [0, 1]


def test_money_by_shop_and_what_a_creation_costs(ana):
    sheet = item(ana, "consumable", "Cats", parts=[{"name": "Cat", "per_unit": 4}])
    buy(ana, sheet, "2026-03-02", "8000", units=2, place="Toko A")  # 8 cats, 2000 each
    buy(ana, item(ana, "durable", "Pen"), "2026-04-01", "15000", place="Toko B")
    buy(ana, item(ana, "durable", "Glue"), "2026-04-02", "3", currency="USD")
    buy(ana, item(ana, "durable", "Gift"), "2026-04-02", None)
    first, second = page(ana, "A", "2026-03-05T10:00:00Z"), page(ana, "B", "2026-04-05T10:00:00Z")
    use(ana, first, sheet, "2026-03-05T10:00:00Z", 3)
    use(ana, second, sheet, "2026-04-05T10:00:00Z", 1)

    stats = call(ana, "get", STATS)
    assert (stats["currency"], stats["spent"], stats["purchases"]) == ("IDR", "31000.00", 3)
    assert stats["spent_other"] == [{"currency": "USD", "total": "3.00"}]
    assert [s["place"] for s in stats["shops"]] == ["Toko A", "Toko B"]
    assert stats["cost_per_creation"] == "4000.00"
    costs = [(c["item"]["name"], c["cost"]) for c in stats["creation_costs"]]
    assert costs == [("A", "6000.00"), ("B", "2000.00")]

    april = call(ana, "get", f"{STATS}?start=2026-04-01&end=2026-04-30")
    assert (april["spent"], april["spent_before"]) == ("15000.00", "16000.00")
    assert (april["creations"], april["creations_before"]) == (1, 1)
    assert april["cost_per_creation"] == "2000.00"
    assert (april["bucket"], len(april["buckets"])) == ("day", 30)
    assert april["buckets"][0] == {
        "start": "2026-04-01",
        "minutes": 0,
        "spent": "15000.00",
        "creations": 0,
    }


def test_all_of_a_creations_cost_counts_whenever_it_was_used(ana):
    sheet = item(ana, "consumable", "Cats")
    buy(ana, sheet, "2026-03-02", "1000", units=9)
    made = page(ana, "Slow", "2026-04-05T10:00:00Z")
    use(ana, made, sheet, "2026-03-20T10:00:00Z", 2)
    use(ana, made, sheet, "2026-04-05T10:00:00Z", 1)
    april = call(ana, "get", f"{STATS}?start=2026-04-01&end=2026-04-30")
    assert [c["cost"] for c in april["creation_costs"]] == ["3000.00"]


def test_where_it_went_is_for_pro_once_that_is_on_sale(ana, settings):
    sheet = item(ana, "consumable", "Cats")
    buy(ana, sheet, "2026-03-02", "1000", units=9, place="Toko A")
    use(ana, page(ana, "A", "2026-04-05T10:00:00Z"), sheet, "2026-04-05T10:00:00Z", 1)
    settings.PRO_ON_SALE = True
    free = call(ana, "get", STATS)
    assert (free["shops"], free["creation_costs"], free["spent"]) == ([], [], "9000.00")
    user = User.objects.get(email="ana@example.com")
    Membership.objects.create(user=user, until=timezone.now() + dt.timedelta(days=1))
    full = call(ana, "get", STATS)
    assert (len(full["shops"]), len(full["creation_costs"])) == (1, 1)


def test_favourites_count_creations_without_what_was_taken_back(ana):
    washi, tape = (item(ana, "consumable", name) for name in ("Washi", "Tape"))
    pen, spare = item(ana, "durable", "Pen"), item(ana, "consumable", "Spare")
    for material in (washi, tape, spare):
        buy(ana, material, "2026-01-01", "100", units=50)
    pages = [page(ana, f"P{i}", f"2026-02-0{i + 1}T10:00:00Z") for i in range(3)]
    for made in pages:
        use(ana, made, washi, "2026-02-03T10:00:00Z", 1)
    use(ana, pages[0], tape, "2026-02-03T10:00:00Z", 30)
    back = use(ana, pages[0], pen, "2026-02-03T10:00:00Z", None)
    use(ana, pages[1], pen, "2026-02-03T10:00:00Z", None)
    call(ana, "post", f"{COLLECTION}/usages/{back['id']}/reverse/", {}, 200)

    stats = call(ana, "get", STATS)
    top = [(f["item"]["name"], f["creations"], f["quantity"]) for f in stats["materials"]]
    assert top == [("Washi", 3, 3), ("Tape", 1, 30)]
    assert [(f["item"]["name"], f["creations"]) for f in stats["tools"]] == [("Pen", 1)]
    assert (stats["waiting_count"], stats["waiting"][0]["name"]) == (1, "Spare")
    assert call(ana, "get", f"{STATS}?end=2026-01-31")["materials"] == []

    home = call(ana, "get", "/api/v1/home/")["stats"]
    assert (home["spent"], home["creations"]) == ("15000.00", 3)
    assert [f["name"] for f in home["favourites"]] == ["Washi", "Tape"]


def test_days_are_the_persons_own(ana):
    # 22:30 UTC on Sunday is Monday morning in Jakarta.
    page(ana, "Early", "2026-03-01T22:30:00Z", tags=["morning"])
    page(ana, "Next week", "2026-03-10T03:00:00Z", tags=["morning", "cat"])
    page(ana, "Later", "2026-04-10T03:00:00Z")
    stats = call(ana, "get", f"{STATS}?utc_offset=420")
    assert stats["days"][0] == {"date": "2026-03-02", "count": 1}
    assert stats["hours"][5] == 1
    assert stats["weekdays"] == [1, 1, 0, 0, 1, 0, 0]
    assert (stats["active_days"], stats["best_streak"]) == (3, 2)
    assert stats["tags"][0] == {"name": "morning", "count": 2}
    only = call(ana, "get", f"{STATS}?utc_offset=420&start=2026-03-02&end=2026-03-02")
    assert only["creations"] == 1


def test_long_periods_have_months_then_years(ana):
    page(ana, "Old", "2016-05-01T10:00:00Z")
    assert call(ana, "get", STATS)["bucket"] == "year"
    year = call(ana, "get", f"{STATS}?start=2025-01-15&end=2026-01-14")
    assert (year["bucket"], year["buckets"][0]["start"]) == ("month", "2025-01-01")
    assert len(year["buckets"]) == 13


def test_only_mine_of_one_hobby_and_likes_from_others(ana):
    budi = client_for("budi@example.com", "budi")
    made = page(ana, "Page", "2026-03-01T10:00:00Z")
    page(budi, "Not mine", "2026-03-01T10:00:00Z")
    for each in (ana, budi):
        each.post(f"{FEED}/{made['id']}/like/")
    stats = call(ana, "get", STATS)
    assert (stats["creations"], stats["likes"]) == (1, 1)
    assert call(ana, "get", f"{STATS}?module=fishing")["creations"] == 0


@pytest.mark.parametrize(
    "query",
    [
        "module=nope",
        "start=soon",
        "start=2026-02-01&end=2026-01-01",
        "start=0001-01-01",
        "utc_offset=9000",
    ],
)
def test_what_makes_no_sense_is_refused(ana, query):
    call(ana, "get", f"{STATS}?{query}", status=400)


@pytest.mark.django_db
def test_stats_need_signing_in():
    assert APIClient().get(STATS).status_code == 401


def test_the_same_queries_however_much_there_is(ana):
    washi = item(ana, "consumable", "Washi")
    buy(ana, washi, "2026-01-01", "100", units=50)

    def more(day: int) -> None:
        made = page(ana, f"P{day}", f"2026-02-0{day}T10:00:00Z")
        use(ana, made, washi, f"2026-02-0{day}T10:00:00Z", 1)
        session(made, f"2026-02-0{day}T09:00:00+00:00", 10, 20)
        item(ana, "consumable", f"New {day}")

    def count() -> int:
        with CaptureQueriesContext(connection) as queries:
            call(ana, "get", f"{STATS}?start=2026-02-01&end=2026-02-28")
        return len(queries)

    more(1)
    before = count()
    for day in range(2, 6):
        more(day)
    assert count() == before
