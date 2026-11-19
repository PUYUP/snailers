"""Collection API: stock per part and lot, usage tracing, reversal, and the ledger."""

import io
import uuid
from typing import Any

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, transaction
from PIL import Image
from rest_framework.test import APIClient

from apps.collection.models import ItemEvent, StockMovement, Usage
from apps.users.models import User

API = "/api/v1/collection"


@pytest.fixture
def client(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user)
    return client


def post(client: APIClient, url: str, data: dict[str, Any], status: int = 201) -> dict[str, Any]:
    response = client.post(f"{API}{url}", data, format="json")
    assert response.status_code == status, response.json()
    return response.json()


def get(client: APIClient, url: str) -> Any:
    response = client.get(f"{API}{url}")
    assert response.status_code == 200, response.json()
    return response.json()


def stock(client: APIClient, item: dict[str, Any]) -> dict[str, int]:
    detail = get(client, f"/items/{item['id']}/")
    return {part["name"]: part["quantity"] for part in detail["parts"]}


def history(client: APIClient, item: dict[str, Any]) -> list[dict[str, Any]]:
    return get(client, f"/items/{item['id']}/history/")["results"]


@pytest.fixture
def sheet(client) -> dict[str, Any]:
    """5 sticker sheets (3 from an older purchase, 2 from a newer one), each with a cat
    and two dogs."""
    sheet = post(
        client,
        "/items/",
        {
            "kind": "consumable",
            "name": "Kucing & Kawan",
            "unit": "sheet",
            "parts": [{"name": "Kucing"}, {"name": "Anjing", "per_unit": 2}],
            "tags": ["#Stiker", "kucing"],
        },
    )
    post(
        client,
        f"/items/{sheet['id']}/lots/",
        {
            "units": 3,
            "acquired_on": "2026-11-12",
            "unit_price": "15000",
            "currency": "idr",
            "place": "Toko A",
            "reason": "lucu, buat jurnal kucing",
        },
    )
    post(client, f"/items/{sheet['id']}/lots/", {"units": 2, "acquired_on": "2026-11-20"})
    return get(client, f"/items/{sheet['id']}/")


@pytest.fixture
def journal(client) -> dict[str, Any]:
    return post(
        client,
        "/items/",
        {"kind": "creation", "name": "Jurnal Selasa malam", "description": "di meja"},
    )


def use(client, creation, material, part=None, quantity=None, status=201, **extra):
    data = {"creation": creation["id"], "material": material["id"], **extra}
    if part:
        data["part"] = next(p["id"] for p in material["parts"] if p["name"] == part)
    if quantity is not None:
        data["quantity"] = quantity
    return post(client, "/usages/", data, status)


@pytest.mark.django_db
def test_purchases_fill_stock_per_part(client, sheet):
    assert stock(client, sheet) == {"Kucing": 5, "Anjing": 10}
    lots = sheet["lots"]
    assert [lot["units"] for lot in lots] == [3, 2]
    assert lots[0]["currency"] == "IDR"
    assert sorted(sheet["tags"]) == ["kucing", "stiker"]


@pytest.mark.django_db
def test_usage_takes_oldest_purchase_first_and_is_traceable(client, sheet, journal):
    old_lot, new_lot = (lot["id"] for lot in sheet["lots"])

    first = use(client, journal, sheet, "Kucing", 1)
    assert first["lots"] == [{"lot": old_lot, "quantity": 1}]
    assert first["reversed_at"] is None

    # 2 cats left in the old purchase: taking 3 spills over into the new one.
    second = use(client, journal, sheet, "Kucing", 3)
    assert second["lots"] == [{"lot": old_lot, "quantity": 2}, {"lot": new_lot, "quantity": 1}]
    assert stock(client, sheet) == {"Kucing": 1, "Anjing": 10}

    # Both directions of the trace.
    used_in = get(client, f"/items/{sheet['id']}/used-in/")["results"]
    assert {u["creation"]["name"] for u in used_in} == {"Jurnal Selasa malam"}
    materials = get(client, f"/items/{journal['id']}/materials/")["results"]
    assert [(m["material"]["name"], m["part_name"], m["quantity"]) for m in materials] == [
        ("Kucing & Kawan", "Kucing", 3),
        ("Kucing & Kawan", "Kucing", 1),
    ]


@pytest.mark.django_db
def test_cannot_use_more_than_in_stock(client, sheet, journal):
    error = use(client, journal, sheet, "Kucing", 6, status=400)
    assert "Only 5 left" in error["quantity"][0]
    assert stock(client, sheet)["Kucing"] == 5


@pytest.mark.django_db
def test_part_is_required_when_an_item_has_several(client, sheet, journal):
    error = use(client, journal, sheet, quantity=1, status=400)
    assert "part" in error


@pytest.mark.django_db
def test_reversal_puts_units_back_into_the_same_purchases(client, sheet, journal):
    usage = use(client, journal, sheet, "Kucing", 4)  # 3 from the old lot, 1 from the new
    reversed_ = post(client, f"/usages/{usage['id']}/reverse/", {"note": "dicabut"}, 200)
    assert reversed_["reversal_note"] == "dicabut"
    assert reversed_["reversed_at"] is not None
    assert stock(client, sheet)["Kucing"] == 5

    # The original usage is kept; only the reversal was added.
    assert Usage.objects.filter(pk=usage["id"]).exists()
    by_lot = {
        lot: sum(m.delta for m in StockMovement.objects.filter(lot_id=lot, part__name="Kucing"))
        for lot in (lot["id"] for lot in sheet["lots"])
    }
    assert list(by_lot.values()) == [3, 2]

    post(client, f"/usages/{usage['id']}/reverse/", {}, 400)  # only once
    assert get(client, f"/items/{sheet['id']}/")["times_used"] == 0


@pytest.mark.django_db
def test_durable_items_count_uses_and_stop_when_used_up(client, journal):
    pen = post(client, "/items/", {"kind": "durable", "name": "Pena hitam"})
    use(client, journal, pen)
    use(client, journal, pen, note="judul")
    assert get(client, f"/items/{pen['id']}/")["times_used"] == 2

    use(client, journal, pen, quantity=1, status=400)  # durable: no quantity

    response = client.patch(f"{API}/items/{pen['id']}/", {"status": "used_up"}, format="json")
    assert response.status_code == 200
    error = use(client, journal, pen, status=400)
    assert "used_up" in error["material"][0].lower().replace(" ", "_")


@pytest.mark.django_db
def test_creations_can_be_materials_but_not_of_themselves(client, journal):
    book = post(client, "/items/", {"kind": "creation", "name": "Buku Jurnal 2026"})
    use(client, book, journal, quantity=1)
    assert stock(client, journal) == {"": 0}  # the page is now part of the book

    use(client, journal, book, quantity=1, status=400)  # book is made from the page
    use(client, book, book, quantity=1, status=400)


@pytest.mark.django_db
def test_lost_units_come_from_the_oldest_purchase(client, sheet):
    kucing = next(p for p in sheet["parts"] if p["name"] == "Kucing")
    part = post(
        client,
        f"/items/{sheet['id']}/adjustments/",
        {"part": kucing["id"], "delta": -4, "reason": "lost", "note": "tumpah teh"},
        200,
    )
    assert part["quantity"] == 1
    post(client, f"/items/{sheet['id']}/adjustments/", {"part": kucing["id"], "delta": -2}, 400)
    assert history(client, sheet)[0]["type"] == "stock_adjusted"


@pytest.mark.django_db
def test_every_change_lands_in_the_history(client, sheet, journal):
    client.patch(
        f"{API}/items/{sheet['id']}/",
        {"name": "Kucing & Kawan vol.1", "tags": ["stiker", "lucu"], "visibility": "public"},
        format="json",
    )
    lot = sheet["lots"][0]
    client.patch(f"{API}/lots/{lot['id']}/", {"unit_price": "14000"}, format="json")
    use(client, journal, sheet, "Anjing", 2)

    events = history(client, sheet)
    assert [e["type"] for e in events] == [
        "used",
        "lot_updated",
        "updated",
        *["acquired"] * 2,
        "created",
    ]
    changes = events[2]["payload"]["changes"]
    assert changes["name"] == {"old": "Kucing & Kawan", "new": "Kucing & Kawan vol.1"}
    assert changes["tags"] == {"old": ["kucing", "stiker"], "new": ["lucu", "stiker"]}
    assert events[1]["payload"]["changes"]["unit_price"] == {"old": "15000.00", "new": "14000.00"}
    assert events[0]["payload"]["creation"]["name"] == "Jurnal Selasa malam"
    assert history(client, journal)[0]["type"] == "material_added"


@pytest.mark.django_db
def test_ledger_rows_cannot_be_changed_or_deleted(client, sheet):
    event = ItemEvent.objects.filter(item_id=sheet["id"]).first()
    assert event is not None
    with pytest.raises(IntegrityError), transaction.atomic():
        ItemEvent.objects.filter(pk=event.pk).update(type="tampered")
    with pytest.raises(IntegrityError), transaction.atomic():
        StockMovement.objects.filter(part__item_id=sheet["id"]).delete()


@pytest.mark.django_db
def test_items_are_private_to_their_owner(client, sheet, journal):
    stranger = APIClient()
    stranger.force_authenticate(User.objects.create_user(email="stranger@example.com"))
    assert stranger.get(f"{API}/items/{sheet['id']}/").status_code == 404
    assert stranger.get(f"{API}/items/").json()["results"] == []

    theirs = stranger.post(f"{API}/items/", {"kind": "creation", "name": "x"}, format="json").json()
    # Can't use someone else's material, nor add to someone else's creation.
    use(client, theirs, sheet, "Kucing", 1, status=404)
    response = stranger.post(
        f"{API}/usages/",
        {"creation": theirs["id"], "material": sheet["id"], "quantity": 1},
        format="json",
    )
    assert response.status_code == 404


@pytest.mark.django_db
def test_hashtags_are_case_insensitive_and_filterable(client, sheet, journal):
    client.patch(f"{API}/items/{journal['id']}/", {"tags": ["#KUCING"]}, format="json")
    assert get(client, "/tags/") == [
        {"name": "kucing", "item_count": 2},
        {"name": "stiker", "item_count": 1},
    ]
    names = [i["name"] for i in get(client, "/items/?tag=%23Kucing")["results"]]
    assert sorted(names) == ["Jurnal Selasa malam", "Kucing & Kawan"]
    assert [i["name"] for i in get(client, "/items/?kind=creation")["results"]] == [
        "Jurnal Selasa malam"
    ]


@pytest.mark.django_db
def test_archived_items_are_hidden_from_the_list(client, sheet):
    client.patch(f"{API}/items/{sheet['id']}/", {"archived": True}, format="json")
    assert get(client, "/items/")["results"] == []
    assert len(get(client, "/items/?archived=true")["results"]) == 1


@pytest.mark.django_db
def test_photos_upload_and_removal_are_logged(client, journal):
    buffer = io.BytesIO()
    Image.new("RGB", (4, 4), "white").save(buffer, "PNG")
    upload = SimpleUploadedFile("page.png", buffer.getvalue(), content_type="image/png")
    response = client.post(
        f"{API}/items/{journal['id']}/photos/",
        {"image": upload, "caption": "halaman 1"},
        format="multipart",
    )
    assert response.status_code == 201, response.json()
    photo = response.json()
    assert get(client, f"/items/{journal['id']}/")["cover_photo"] == photo["image"]

    assert client.delete(f"{API}/photos/{photo['id']}/").status_code == 204
    assert [e["type"] for e in history(client, journal)[:2]] == ["photo_removed", "photo_added"]


@pytest.mark.django_db
def test_client_generated_ids_are_kept(client):
    item_id = uuid.uuid7()
    item = post(client, "/items/", {"id": str(item_id), "kind": "durable", "name": "Lem"})
    assert item["id"] == str(item_id)


@pytest.mark.django_db
def test_shop_link_must_be_a_url_or_empty(client, sheet):
    post(client, f"/items/{sheet['id']}/lots/", {"place_url": "not a url"}, 400)
    lot = post(client, f"/items/{sheet['id']}/lots/", {"place_url": "https://shop.example/x"})
    assert lot["place_url"] == "https://shop.example/x"
    assert post(client, f"/items/{sheet['id']}/lots/", {"place_url": ""})["place_url"] == ""
