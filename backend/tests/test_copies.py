"""The collection on a phone without a connection: the copy it keeps, and what it tells later."""

# ruff: noqa: F811 (fixtures)

import datetime as dt
import uuid
from typing import Any

import pytest
from django.utils import timezone
from rest_framework.test import APIClient

from apps.collection import copies
from apps.collection.models import Item, ItemEvent, ItemPart, StockMovement, Usage
from apps.live import services as live
from apps.live.models import LiveSession
from apps.users.models import User
from tests.device import uploaded
from tests.test_collection import (  # noqa: F401 (fixtures)
    API,
    client,
    get,
    history,
    journal,
    jpeg_with_gps,
    post,
    sheet,
    stock,
    time_machine,
    upload,
    use,
)

pytestmark = pytest.mark.django_db


def patch(client: APIClient, url: str, data: dict[str, Any], status: int = 200) -> dict[str, Any]:
    response = client.patch(f"{API}{url}", data, format="json")
    assert response.status_code == status, response.json()
    return response.json()


def ask(client: APIClient, after: str = "") -> dict[str, Any]:
    response = client.get(f"{API}/copy/", {"after": after} if after else {})
    assert response.status_code == 200, response.content
    return response.json()


class Phone:
    """Keeps a copy the way the app does: what comes takes the place of what was there."""

    def __init__(self, client: APIClient) -> None:
        self.client = client
        self.after = ""
        self.items: dict[str, Any] = {}
        self.usages: dict[str, Any] = {}
        self.events: dict[str, Any] = {}

    def pull(self) -> list[dict[str, Any]]:
        parts: list[dict[str, Any]] = []
        while not parts or parts[-1]["more"]:
            parts.append(ask(self.client, self.after))
            self.after = parts[-1]["next"]
            for name in ("items", "usages", "events"):
                getattr(self, name).update({row["id"]: row for row in parts[-1][name]})
        return parts


@pytest.fixture
def busy(client, sheet, journal) -> dict[str, dict[str, Any]]:
    """A bit of everything."""
    pen = post(client, "/items/", {"kind": "durable", "name": "Pena"})
    washi = post(client, "/items/", {"kind": "consumable", "name": "Washi", "purchase": {}})
    first = use(client, journal, sheet, "Kucing", 4)
    use(client, journal, pen, note="judul")
    undone = use(client, journal, washi, quantity=1)
    post(client, f"/usages/{undone['id']}/reverse/", {"note": "salah"}, 200)
    upload(client, sheet)
    patch(client, f"/items/{sheet['id']}/", {"visibility": "unlisted"})
    return {"sheet": sheet, "journal": journal, "pen": pen, "washi": washi, "usage": first}


@pytest.fixture
def small_parts(monkeypatch):
    for name, size in (("ITEMS", 2), ("USAGES", 1), ("EVENTS", 3), ("CHANGES", 2)):
        monkeypatch.setattr(copies, name, size)


def assert_same(client: APIClient, phone: Phone) -> None:
    """The phone has what the server would show."""
    items = {str(pk) for pk in Item.objects.values_list("pk", flat=True)}
    assert set(phone.items) == items
    for pk, item in phone.items.items():
        shown = get(client, f"/items/{pk}/")
        assert {**item, "days_left": None} == {**shown, "days_left": None}  # goes by the day
        events = [phone.events[event["id"]] for event in history(client, item)]
        assert all(event["item"] == pk for event in events)
        used = get(client, f"/items/{pk}/used-in/")["results"]
        kept = [usage for usage in phone.usages.values() if usage["material"] == pk]
        assert {usage["id"] for usage in used} == {usage["id"] for usage in kept}
        for usage in used:
            usage["creation"], usage["material"] = usage["creation"]["id"], pk
            assert phone.usages[usage["id"]] == usage


def test_a_copy_is_everything_there_is(client, busy, small_parts):
    phone = Phone(client)
    parts = phone.pull()
    assert len(parts) > 6
    assert all(len(part["items"]) <= 4 for part in parts)
    assert_same(client, phone)
    assert len(phone.events) == ItemEvent.objects.count()


def test_afterwards_only_what_changed(client, busy, monkeypatch):
    monkeypatch.setattr(copies, "OVERLAP", dt.timedelta())
    phone = Phone(client)
    phone.pull()

    [nothing] = phone.pull()
    assert (nothing["items"], nothing["usages"], nothing["events"]) == ([], [], [])

    used = use(client, busy["journal"], busy["sheet"], "Anjing", 2)
    [part] = phone.pull()
    assert {item["id"] for item in part["items"]} == {busy["sheet"]["id"], busy["journal"]["id"]}
    assert [usage["id"] for usage in part["usages"]] == [used["id"]]
    assert [event["type"] for event in part["events"]] == ["used", "material_added"]
    assert_same(client, phone)

    # Taken back: the usage is told again, as it is now.
    post(client, f"/usages/{used['id']}/reverse/", {}, 200)
    phone.pull()
    assert phone.usages[used["id"]]["reversed_at"]
    assert_same(client, phone)


def test_a_change_that_was_still_being_written_is_not_missed(client, busy):
    """Time is read before a change is committed, so each time the last minutes come again."""
    phone = Phone(client)
    phone.pull()
    [again] = phone.pull()
    assert len(again["events"]) == ItemEvent.objects.count()
    # And no more than those.
    old = timezone.now() + dt.timedelta(minutes=5)
    monkey = pytest.MonkeyPatch()
    monkey.setattr("apps.collection.copies.timezone.now", lambda: old)
    phone.pull()
    [nothing] = phone.pull()
    monkey.undo()
    assert nothing["events"] == []


def test_many_changes_come_in_parts_too(client, busy, small_parts):
    phone = Phone(client)
    phone.pull()
    for index in range(5):
        patch(client, f"/items/{busy['pen']['id']}/", {"name": f"Pena {index}"})
    parts = phone.pull()
    assert len(parts) > 2
    assert_same(client, phone)


def test_a_copy_is_only_of_what_is_mine(client, busy):
    stranger = APIClient()
    stranger.force_authenticate(User.objects.create_user(email="stranger@example.com"))
    phone = Phone(stranger)
    phone.pull()
    assert (phone.items, phone.usages, phone.events) == ({}, {}, {})
    assert APIClient().get(f"{API}/copy/").status_code == 401
    for wrong in ("x", "items.x.1", "since.1", "since.99999999999999999999.0", "events.a.b.c"):
        assert client.get(f"{API}/copy/", {"after": wrong}).status_code == 400


def test_what_a_moderator_did_to_others_is_not_in_their_copy(client, user, journal):
    from apps.collection.services import take_down

    theirs = Item.objects.create(
        owner=User.objects.create_user(email="other@example.com"), kind="creation", name="x"
    )
    take_down(theirs, user)
    phone = Phone(client)
    phone.pull()
    assert set(phone.items) == {journal["id"]}
    assert {event["item"] for event in phone.events.values()} == {journal["id"]}


def test_a_live_session_that_ends_unfinished_is_a_change_too(client, user, monkeypatch):
    monkeypatch.setattr(copies, "OVERLAP", dt.timedelta())
    phone = Phone(client)
    session = live.start(user, name="Jurnal")
    phone.pull()
    LiveSession.objects.update(started_at=timezone.now() - dt.timedelta(minutes=7))
    live.cancel(session)
    phone.pull()
    assert phone.items[str(session.creation_id)]["live_minutes"] == 7


def test_only_the_first_photos_of_one_with_hundreds(client, journal, monkeypatch):
    monkeypatch.setattr(copies, "PHOTOS", 2)
    photos = [upload(client, journal)["id"] for _ in range(3)]
    phone = Phone(client)
    phone.pull()
    assert [photo["id"] for photo in phone.items[journal["id"]]["photos"]] == photos[:2]


def test_a_picture_keeps_its_name_when_its_address_changes(client, sheet, journal):
    photo = upload(client, sheet)
    use(client, journal, sheet, "Kucing", 1)
    with time_machine(hours=24):
        later = get(client, f"/items/{sheet['id']}/")["photos"][0]
    for size in ("image", "thumbnail"):
        address, name = photo[size].split("#")
        assert later[size].split("#")[1] == name
        assert later[size].split("#")[0] != address
    assert photo["image"].split("#")[1] != photo["thumbnail"].split("#")[1]

    [material] = get(client, f"/items/{journal['id']}/materials/")["results"]
    [listed] = get(client, "/items/?inventory=true")["results"]
    assert material["material"]["thumbnail"] == listed["cover_photo"] == photo["thumbnail"]


# ------------------------------------------------------------------------ told later ----


def ago(minutes: int) -> str:
    return (timezone.now() - dt.timedelta(minutes=minutes)).isoformat()


def test_what_was_used_was_there(client, sheet, journal):
    """5 cats by the count, 7 used while there was no connection."""
    kucing = next(part["id"] for part in sheet["parts"] if part["name"] == "Kucing")
    usage = {"creation": journal["id"], "material": sheet["id"], "part": kucing, "quantity": 7}
    post(client, "/usages/", usage, 400)
    at = ago(60)
    used = post(client, "/usages/", {**usage, "late": True, "occurred_at": at})
    assert dt.datetime.fromisoformat(used["occurred_at"]) == dt.datetime.fromisoformat(at)
    assert sum(lot["quantity"] for lot in used["lots"]) == 7
    assert stock(client, sheet) == {"Kucing": 0, "Anjing": 10}

    [event, corrected] = history(client, sheet)[:2]
    assert (event["type"], corrected["type"]) == ("used", "stock_adjusted")
    assert corrected["payload"] == {
        "part": "Kucing",
        "delta": 2,
        "reason": "adjusted",
        "note": "",
        "automatic": True,
    }
    # The count and the ledger agree.
    part = ItemPart.objects.get(pk=kucing)
    assert sum(part.movements.values_list("delta", flat=True)) == 0

    # Used up in the meantime, which only happened by itself.
    washi = post(client, "/items/", {"kind": "consumable", "name": "Washi", "purchase": {}})
    use(client, journal, washi, quantity=1)
    assert get(client, f"/items/{washi['id']}/")["status"] == "used_up"
    post(
        client,
        "/usages/",
        {"creation": journal["id"], "material": washi["id"], "quantity": 2, "late": True},
    )
    assert get(client, f"/items/{washi['id']}/")["status"] == "used_up"
    assert [event["type"] for event in history(client, washi)[:3]] == [
        "used",
        "stock_adjusted",
        "updated",
    ]


def test_a_creation_made_without_a_connection_is_not_lost(client, sheet):
    kucing = next(part["id"] for part in sheet["parts"] if part["name"] == "Kucing")
    made = {
        "kind": "creation",
        "name": "Di kereta",
        "materials": [{"material": sheet["id"], "part": kucing, "quantity": 6}],
    }
    post(client, "/items/", made, 400)
    at = ago(90)
    creation = post(client, "/items/", {**made, "late": True, "occurred_at": at})
    assert dt.datetime.fromisoformat(creation["published_at"]) == dt.datetime.fromisoformat(at)
    assert stock(client, sheet)["Kucing"] == 0


def test_a_creation_is_still_in_one_place_only(client, journal):
    books = [post(client, "/items/", {"kind": "creation", "name": f"Buku {i}"}) for i in range(2)]
    use(client, books[0], journal, quantity=1)
    use(client, books[1], journal, quantity=1, status=400, late=True)
    # Nor is it made from what it's in.
    use(client, journal, books[0], quantity=1, status=400, late=True)


def test_no_more_is_lost_than_there_is(client, sheet):
    kucing = next(part["id"] for part in sheet["parts"] if part["name"] == "Kucing")
    lost = {"part": kucing, "delta": -8, "reason": "lost"}
    url = f"/items/{sheet['id']}/adjustments/"
    post(client, url, lost, 400)
    assert post(client, url, {**lost, "late": True}, 200)["quantity"] == 0
    assert history(client, sheet)[0]["payload"]["delta"] == -5
    # Nothing left to lose, and nothing to say about it.
    events = len(history(client, sheet))
    assert post(client, url, {**lost, "late": True}, 200)["quantity"] == 0
    assert len(history(client, sheet)) == events


def test_what_was_changed_since_stays(client, sheet):
    """On the tablet at noon; the phone tells in the evening what it did in the morning."""
    url = f"/items/{sheet['id']}/"
    morning = {"late": True, "occurred_at": ago(300)}
    noon = {"name": "Siang", "tags": ["siang"], "occurred_at": ago(60)}
    patch(client, url, noon)
    changed = patch(client, url, {"name": "Pagi", "unit": "lembar", "tags": ["pagi"], **morning})
    assert (changed["name"], changed["unit"], changed["tags"]) == ("Siang", "lembar", ["siang"])
    # What's later counts, and so does what comes without saying that it's late.
    changed = patch(client, url, {"name": "Malam", "late": True, "occurred_at": ago(5)})
    assert changed["name"] == "Malam"
    assert patch(client, url, {"name": "Sekarang"})["name"] == "Sekarang"

    # Used up by the count alone is nobody's decision.
    washi = post(client, "/items/", {"kind": "consumable", "name": "Washi", "purchase": {}})
    post(client, f"/items/{washi['id']}/adjustments/", {"delta": -1}, 200)
    assert (
        patch(client, f"/items/{washi['id']}/", {"status": "lost", **morning})["status"] == "lost"
    )

    first, second = (lot["id"] for lot in sheet["lots"])
    patch(client, f"/lots/{first}/", {"place": "Siang", "occurred_at": ago(60)})
    assert patch(client, f"/lots/{first}/", {"place": "Pagi", **morning})["place"] == "Siang"
    assert patch(client, f"/lots/{second}/", {"place": "Pagi", **morning})["place"] == "Pagi"


def test_undone_is_undone(client, sheet, journal):
    usage = use(client, journal, sheet, "Kucing", 2)
    url = f"/usages/{usage['id']}/reverse/"
    post(client, url, {"note": "lepas"}, 200)
    post(client, url, {}, 400)
    again = post(client, url, {"late": True, "note": "lagi"}, 200)
    assert again["reversal_note"] == "lepas"
    assert stock(client, sheet)["Kucing"] == 5


def test_what_comes_twice_is_there_once(client, sheet, journal):
    """The answer was lost, and hours later the phone sends it again."""

    def new() -> str:
        return str(uuid.uuid7())

    whole = {"id": new(), "part_id": new(), "kind": "consumable", "name": "Washi"}
    item = post(client, "/items/", whole)
    assert item["parts"][0]["id"] == whole["part_id"]
    one_id = new()
    designs = {"kind": "consumable", "name": "Stiker", "parts": [{"id": one_id, "name": "Satu"}]}
    sheet_too = post(client, "/items/", designs)
    assert sheet_too["parts"][0]["id"] == one_id
    post(client, "/items/", designs, 409)

    items = f"/items/{item['id']}"
    lot = {"id": new(), "units": 2}
    correction = {"id": new(), "delta": 3}
    photo = {"id": new(), "photo": uploaded(client, jpeg_with_gps((40, 30)))}
    assert post(client, f"{items}/lots/", lot)["id"] == lot["id"]
    assert post(client, f"{items}/adjustments/", correction, 200)["quantity"] == 5
    assert post(client, f"{items}/photos/", photo)["id"] == photo["id"]
    post(client, f"{items}/lots/", lot, 409)
    post(client, f"{items}/adjustments/", correction, 409)
    photo["photo"] = uploaded(client, jpeg_with_gps((40, 30)))
    post(client, f"{items}/photos/", photo, 409)
    assert stock(client, item) == {"": 5}
    assert len(get(client, f"{items}/")["photos"]) == 1

    # A design: the one part becomes the first, with the id it has.
    one = post(client, "/items/", {"kind": "consumable", "name": "Kertas"})
    part, parts = one["parts"][0]["id"], f"/items/{one['id']}/parts/"
    assert post(client, parts, {"id": part, "name": "Garis"})["id"] == part
    post(client, parts, {"id": part, "name": "Garis"}, 409)
    second = {"id": new(), "name": "Titik"}
    assert post(client, parts, second)["id"] == second["id"]
    post(client, parts, second, 409)
    assert stock(client, one) == {"Garis": 0, "Titik": 0}


def test_nothing_happens_later_than_now(client, sheet, journal):
    """The clock of a phone can be a day ahead."""
    tomorrow = (timezone.now() + dt.timedelta(days=1)).isoformat()
    usage = use(client, journal, sheet, "Kucing", 1, occurred_at=tomorrow)
    assert dt.datetime.fromisoformat(usage["occurred_at"]) <= timezone.now()
    made = post(client, "/items/", {"kind": "creation", "name": "x", "occurred_at": tomorrow})
    assert dt.datetime.fromisoformat(made["published_at"]) <= timezone.now()


def test_everything_says_when_it_happened(client, sheet):
    at = ago(120)
    moment = dt.datetime.fromisoformat(at)
    post(client, "/items/", {"kind": "consumable", "name": "A", "purchase": {}, "occurred_at": at})
    assert set(ItemEvent.objects.filter(item__name="A").values_list("occurred_at", flat=True)) == {
        moment
    }
    assert StockMovement.objects.get(part__item__name="A").occurred_at == moment

    photo = {"photo": uploaded(client, jpeg_with_gps((40, 30))), "occurred_at": at}
    photo = post(client, f"/items/{sheet['id']}/photos/", photo)
    patch(client, f"/photos/{photo['id']}/", {"caption": "Depan", "occurred_at": at})
    part = sheet["parts"][0]["id"]
    patch(client, f"/parts/{part}/", {"name": "Kucing hitam", "occurred_at": at})
    for event in history(client, sheet)[:3]:
        assert dt.datetime.fromisoformat(event["occurred_at"]) == moment
    assert Usage.objects.count() == 0


def test_fresh_addresses_for_photos(client, sheet):
    mine = [upload(client, sheet) for _ in range(2)]
    theirs = APIClient()
    theirs.force_authenticate(User.objects.create_user("other@example.com", "x"))
    ids = ",".join(photo["id"] for photo in mine)
    answer = client.get(f"{API}/photos/", {"ids": f"{ids},{uuid.uuid4()}"})
    assert answer.status_code == 200
    assert {photo["id"]: photo["thumbnail"] for photo in answer.json()} == {
        photo["id"]: photo["thumbnail"] for photo in mine
    }
    assert theirs.get(f"{API}/photos/", {"ids": ids}).json() == []
    assert client.get(f"{API}/photos/").json() == []
    assert client.get(f"{API}/photos/", {"ids": "what"}).status_code == 400
    many = ",".join([*(str(uuid.uuid4()) for _ in range(50)), mine[0]["id"]])
    assert client.get(f"{API}/photos/", {"ids": many}).json() == []
