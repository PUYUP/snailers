"""Collection API: stock per part and lot, usage tracing, reversal, and the ledger."""

import contextlib
import datetime as dt
import importlib
import io
import time
import uuid
from typing import Any
from unittest import mock

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, transaction
from django.utils import timezone
from PIL import Image
from rest_framework.test import APIClient

from apps.collection import services
from apps.collection.models import Item, ItemEvent, ItemPart, ItemPhoto, StockMovement, Usage
from apps.core.media import SIGNED_URL_WINDOW, signed_url
from apps.users.models import User
from tests.device import uploaded
from tests.test_auth_flow import PASSWORD

API = "/api/v1/collection"


@contextlib.contextmanager
def time_machine(*, hours: int):
    """Shift `time.time()` (used by signed media URLs) into the future."""
    with mock.patch("apps.core.media.time.time", return_value=time.time() + hours * 3600):
        yield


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
    # The list tells it too, also when it's searched or narrowed down.
    for query in ("", "?kind=durable&search=pena"):
        listed = {item["id"]: item for item in get(client, f"/items/{query}")["results"]}
        assert listed[pen["id"]]["times_used"] == 2
        if not query:
            assert listed[journal["id"]]["times_used"] == 0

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
def test_an_archived_item_can_be_opened_and_brought_back(client, sheet):
    url = f"/items/{sheet['id']}"
    client.patch(f"{API}{url}/", {"archived": True}, format="json")
    assert get(client, f"{url}/")["archived"] is True
    assert get(client, f"{url}/history/")["results"][0]["type"] == "updated"
    part = sheet["parts"][0]["id"]
    post(client, f"{url}/adjustments/", {"part": part, "delta": 1}, 200)
    response = client.patch(f"{API}{url}/", {"archived": False}, format="json")
    assert (response.status_code, response.json()["archived"]) == (200, False)
    assert len(get(client, "/items/")["results"]) == 1


@pytest.mark.django_db
def test_photos_upload_and_removal_are_logged(client, journal):
    buffer = io.BytesIO()
    Image.new("RGB", (4, 4), "white").save(buffer, "PNG")
    upload = SimpleUploadedFile("page.png", buffer.getvalue(), content_type="image/png")
    response = client.post(
        f"{API}/items/{journal['id']}/photos/",
        {"photo": uploaded(client, upload), "caption": "halaman 1"},
        format="json",
    )
    assert response.status_code == 201, response.json()
    photo = response.json()
    assert get(client, f"/items/{journal['id']}/")["cover_photo"] == photo["thumbnail"]

    assert client.delete(f"{API}/photos/{photo['id']}/").status_code == 204
    assert [e["type"] for e in history(client, journal)[:2]] == ["photo_removed", "photo_added"]


@pytest.mark.django_db
def test_client_generated_ids_are_kept(client):
    item_id = uuid.uuid7()
    glue = {"id": str(item_id), "kind": "durable", "name": "Lem"}
    item = post(client, "/items/", glue)
    assert item["id"] == str(item_id)
    # Once.
    post(client, "/items/", {**glue, "name": "Gunting"}, 409)
    assert get(client, f"/items/{item_id}/")["name"] == "Lem"


@pytest.mark.django_db
def test_an_item_and_how_it_was_bought_come_together(client):
    stickers = {
        "kind": "consumable",
        "name": "Kucing",
        "parts": [{"name": "Satu"}, {"name": "Dua", "per_unit": 2}],
    }
    bought = {"units": 3, "unit_price": "15000", "currency": "idr", "place": "Toko A"}
    item = post(client, "/items/", {**stickers, "purchase": bought})
    assert {part["name"]: part["quantity"] for part in item["parts"]} == {"Satu": 3, "Dua": 6}
    assert [(lot["units"], lot["currency"]) for lot in item["lots"]] == [(3, "IDR")]
    assert [event["type"] for event in history(client, item)] == ["acquired", "created"]

    # Bought right away what was on the wishlist: it's owned.
    owned = post(client, "/items/", {**stickers, "status": "wanted", "purchase": bought})
    assert owned["status"] == "active"

    # Nothing is left of one that can't be saved whole.
    post(client, "/items/", {**stickers, "purchase": {**bought, "place_url": "toko"}}, 400)
    post(client, "/items/", {"kind": "creation", "name": "Jurnal", "purchase": bought}, 400)
    assert Item.objects.count() == 2


@pytest.mark.django_db
def test_shop_link_must_be_a_url_or_empty(client, sheet):
    post(client, f"/items/{sheet['id']}/lots/", {"place_url": "not a url"}, 400)
    lot = post(client, f"/items/{sheet['id']}/lots/", {"place_url": "https://shop.example/x"})
    assert lot["place_url"] == "https://shop.example/x"
    assert post(client, f"/items/{sheet['id']}/lots/", {"place_url": ""})["place_url"] == ""


# ------------------------------------------------------------------ photos & media ----


def jpeg_with_gps(size=(3000, 2000)) -> SimpleUploadedFile:
    image = Image.new("RGB", size, "white")
    exif = Image.Exif()
    exif[0x8825] = {2: (6.0, 10.0, 0.0), 4: (106.0, 49.0, 0.0)}  # GPSInfo: lat/long
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", exif=exif)
    return SimpleUploadedFile("IMG_1234.jpg", buffer.getvalue(), content_type="image/jpeg")


def upload(client, item, file=None, caption="") -> dict[str, Any]:
    response = client.post(
        f"{API}/items/{item['id']}/photos/",
        {"photo": uploaded(client, file or jpeg_with_gps((40, 30))), "caption": caption},
        format="json",
    )
    assert response.status_code == 201, response.json()
    return response.json()


@pytest.mark.django_db
def test_photos_keep_their_shape_but_lose_name_and_metadata(client, journal):
    upload(client, journal, jpeg_with_gps())
    photo = ItemPhoto.objects.get(item_id=journal["id"])

    assert "IMG_1234" not in (photo.image.name or "")  # random name, nothing from the phone
    with Image.open(photo.image) as full:
        assert full.size == (2400, 1600)  # 3000x2000: capped, not cropped
        assert not full.getexif()  # GPS and everything else gone
    with Image.open(photo.thumbnail) as thumb:
        assert thumb.size == (640, 427)
    assert get(client, f"/items/{journal['id']}/")["photos"][0]["aspect_ratio"] == 1.5
    assert get(client, "/items/?kind=creation")["results"][0]["cover_aspect_ratio"] == 1.5


@pytest.mark.django_db
def test_sideways_phone_photos_report_their_upright_shape(client, journal):
    image = Image.new("RGB", (400, 300), "white")
    exif = Image.Exif()
    exif[0x0112] = 6  # stored sideways, shown upright: 300x400
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", exif=exif)
    file = SimpleUploadedFile("x.jpg", buffer.getvalue(), content_type="image/jpeg")
    assert upload(client, journal, file)["aspect_ratio"] == 0.75


@pytest.mark.django_db
def test_history_shows_the_cover_of_what_was_used(client, sheet, journal):
    use(client, journal, sheet, "Anjing", 2)
    assert history(client, journal)[0]["thumbnail"] is None
    photo = upload(client, sheet)

    assert history(client, journal)[0]["thumbnail"] == photo["thumbnail"]
    assert [e["thumbnail"] for e in history(client, sheet)] == [None] * 5


@pytest.mark.django_db
def test_photo_urls_are_signed_and_tamper_proof(client, journal):
    photo = upload(client, journal)
    anonymous = APIClient()
    assert anonymous.get(photo["thumbnail"]).status_code == 200  # the URL is the key
    address = photo["thumbnail"].split("#")[0]
    assert anonymous.get(address[:-3] + "abc/").status_code == 404

    stored = ItemPhoto.objects.get(pk=photo["id"])
    with time_machine(hours=13):  # past the signature window
        assert anonymous.get(photo["thumbnail"]).status_code == 404
    assert signed_url(stored.thumbnail) == signed_url(stored.thumbnail)  # stable: cacheable


@pytest.mark.django_db
def test_photo_urls_stay_the_same_for_hours_so_the_app_can_cache_them(client, journal):
    stored = ItemPhoto.objects.get(pk=upload(client, journal)["id"])
    now = time.time()
    window = SIGNED_URL_WINDOW

    def url_at(moment: float) -> str | None:
        with (
            mock.patch("apps.core.media.time.time", return_value=moment),
            mock.patch("django.core.signing.time.time", return_value=moment),
        ):
            return signed_url(stored.thumbnail)

    start = now - now % window  # the start of the current window
    assert url_at(start + 1) == url_at(start + 61) == url_at(start + window - 1)
    assert url_at(start + window) != url_at(start + 1)  # a new window, a new URL


@pytest.mark.django_db
def test_with_object_storage_the_stable_url_redirects_to_a_fresh_presigned_one(
    client, journal, settings
):
    photo = upload(client, journal)
    settings.MEDIA_SIGNED_BY_STORAGE = True
    with mock.patch(
        "apps.core.media.default_storage.url", return_value="https://bucket.example/x?sig=1"
    ):
        response = APIClient().get(photo["thumbnail"])
    assert response.status_code == 302
    assert response["Location"] == "https://bucket.example/x?sig=1"
    assert response["Cache-Control"] == "private, no-store"


@pytest.mark.django_db
def test_photos_can_be_reordered(client, journal):
    first, second, third = (upload(client, journal, caption=c) for c in "abc")
    response = client.patch(f"{API}/photos/{third['id']}/", {"position": 0}, format="json")
    assert response.status_code == 200
    photos = get(client, f"/items/{journal['id']}/")["photos"]
    assert [p["caption"] for p in photos] == ["c", "a", "b"]
    assert [p["position"] for p in photos] == [0, 1, 2]
    client.delete(f"{API}/photos/{first['id']}/")
    assert [p["position"] for p in get(client, f"/items/{journal['id']}/")["photos"]] == [0, 1]
    assert second["caption"] == "b"


# ----------------------------------------------------------------------- designs ----


@pytest.mark.django_db
def test_designs_added_later_get_units_from_past_purchases(client, sheet):
    part = post(client, f"/items/{sheet['id']}/parts/", {"name": "Burung", "per_unit": 3})
    assert part["quantity"] == 15  # 5 sheets bought so far x 3
    assert stock(client, sheet) == {"Kucing": 5, "Anjing": 10, "Burung": 15}

    response = client.patch(f"{API}/parts/{part['id']}/", {"name": "Bird"}, format="json")
    assert response.json()["name"] == "Bird"
    assert [e["type"] for e in history(client, sheet)[:2]] == ["part_renamed", "part_added"]


@pytest.mark.django_db
def test_an_item_counted_as_a_whole_can_be_broken_down_only_before_stock(client):
    tape = post(client, "/items/", {"kind": "consumable", "name": "Washi"})
    post(client, f"/items/{tape['id']}/parts/", {"name": "Gold"})
    assert stock(client, tape) == {"Gold": 0}

    roll = post(client, "/items/", {"kind": "consumable", "name": "Roll"})
    post(client, f"/items/{roll['id']}/lots/", {"units": 2})
    post(client, f"/items/{roll['id']}/parts/", {"name": "Gold"}, 400)


# ----------------------------------------------------------------- sharing ----


@pytest.fixture
def shared_journal(client, sheet, journal) -> dict[str, Any]:
    secret = post(client, "/items/", {"kind": "consumable", "name": "Stiker rahasia 18+"})
    post(client, f"/items/{secret['id']}/lots/", {"units": 1})
    use(client, journal, get(client, f"/items/{secret['id']}/"), quantity=1)
    use(client, journal, sheet, "Kucing", 2)
    client.patch(f"{API}/items/{sheet['id']}/", {"visibility": "public"}, format="json")
    response = client.patch(
        f"{API}/items/{journal['id']}/", {"visibility": "unlisted"}, format="json"
    )
    return response.json()


@pytest.mark.django_db
def test_private_items_have_no_public_page(client, journal):
    assert get(client, f"/items/{journal['id']}/")["share_url"] is None
    assert APIClient().get(f"/api/v1/public/items/{journal['id']}/").status_code == 404
    assert APIClient().get(f"/s/{journal['id']}/").status_code == 404


@pytest.mark.django_db
def test_shared_creation_hides_private_materials(shared_journal):
    assert shared_journal["share_url"].endswith(f"/s/{shared_journal['id']}/")
    data = APIClient().get(f"/api/v1/public/items/{shared_journal['id']}/").json()
    assert [(m["name"], m["part_name"], m["quantity"]) for m in data["materials"]] == [
        ("Kucing & Kawan", "Kucing", 2)
    ]
    assert data["materials"][0]["share_url"]  # the sticker sheet is public too
    assert data["hidden_materials"] == 1

    page = APIClient().get(shared_journal["share_url"])
    assert page.status_code == 200
    html = page.content.decode()
    assert "Jurnal Selasa malam" in html
    assert "Kucing &amp; Kawan" in html
    assert "rahasia" not in html
    assert "+1 private" in html
    assert page["X-Robots-Tag"] == "noindex"  # unlisted


@pytest.mark.django_db
def test_purchase_details_are_shared_only_as_chosen(client, sheet):
    client.patch(f"{API}/items/{sheet['id']}/", {"visibility": "public"}, format="json")
    public = APIClient()
    assert public.get(f"/api/v1/public/items/{sheet['id']}/").json()["purchases"] == []

    client.patch(
        f"{API}/items/{sheet['id']}/",
        {"shared_acquisition_fields": ["price", "reason"]},
        format="json",
    )
    first = public.get(f"/api/v1/public/items/{sheet['id']}/").json()["purchases"][0]
    assert first["unit_price"] == "15000.00"
    assert first["currency"] == "IDR"
    assert first["reason"] == "lucu, buat jurnal kucing"
    assert first["place"] is None
    assert first["acquired_on"] is None


@pytest.mark.django_db
def test_archived_items_stop_being_shared(client, sheet):
    client.patch(f"{API}/items/{sheet['id']}/", {"visibility": "public"}, format="json")
    client.patch(f"{API}/items/{sheet['id']}/", {"archived": True}, format="json")
    assert APIClient().get(f"/api/v1/public/items/{sheet['id']}/").status_code == 404


# ------------------------------------------------------------ account erasure ----


@pytest.mark.django_db
def test_deleting_the_account_erases_the_whole_collection(client, user, shared_journal):
    upload(client, shared_journal)
    other = APIClient()
    other_user = User.objects.create_user(email="other@example.com")
    other.force_authenticate(other_user)
    theirs = other.post(f"{API}/items/", {"kind": "durable", "name": "Pen"}, format="json")

    wrong = client.post("/api/v1/users/me/delete/", {"password": "nope"}, format="json")
    assert wrong.status_code == 400
    response = client.post("/api/v1/users/me/delete/", {"password": PASSWORD}, format="json")
    assert response.status_code == 204

    assert not User.objects.filter(pk=user.pk).exists()
    assert not Item.objects.filter(owner_id=user.pk).exists()
    assert not ItemEvent.objects.filter(actor_id=user.pk).exists()
    assert not StockMovement.objects.filter(part__item__owner_id=user.pk).exists()
    # Someone else's collection is untouched, and the ledger is append-only again.
    assert other.get(f"{API}/items/{theirs.json()['id']}/").status_code == 200
    with pytest.raises(IntegrityError), transaction.atomic():
        ItemEvent.objects.filter(actor=other_user).delete()


# ----------------------------------------------------------------- stock check ----


@pytest.mark.django_db
def test_stock_check_finds_and_repairs_drift(sheet):
    assert services.check_stock() == []
    ItemPart.objects.filter(item_id=sheet["id"], name="Kucing").update(quantity=99)
    [mismatch] = services.check_stock(fix=True)
    assert (mismatch["cached"], mismatch["ledger"]) == (99, 5)
    assert services.check_stock() == []


# ------------------------------------------------- creations made with materials ----


def part_id(item: dict[str, Any], name: str) -> str:
    return next(p["id"] for p in item["parts"] if p["name"] == name)


@pytest.mark.django_db
def test_a_creation_is_created_with_its_materials(client, sheet):
    pen = post(client, "/items/", {"kind": "durable", "name": "Pena hitam"})
    journal = post(
        client,
        "/items/",
        {
            "kind": "creation",
            "name": "Jurnal Rabu",
            "materials": [
                {"material": sheet["id"], "part": part_id(sheet, "Kucing"), "quantity": 2},
                {"material": sheet["id"], "part": part_id(sheet, "Anjing"), "quantity": 1},
                {"material": pen["id"], "note": "judul"},
            ],
        },
    )
    assert stock(client, sheet) == {"Kucing": 3, "Anjing": 9}
    materials = get(client, f"/items/{journal['id']}/materials/")["results"]
    assert sorted((m["material"]["name"], m["part_name"], m["quantity"]) for m in materials) == [
        ("Kucing & Kawan", "Anjing", 1),
        ("Kucing & Kawan", "Kucing", 2),
        ("Pena hitam", None, None),
    ]
    assert get(client, f"/items/{pen['id']}/")["times_used"] == 1


@pytest.mark.django_db
def test_nothing_is_saved_when_one_material_cannot_be_used(client, sheet):
    before = Item.objects.count()
    error = post(
        client,
        "/items/",
        {
            "kind": "creation",
            "name": "Jurnal gagal",
            "materials": [
                {"material": sheet["id"], "part": part_id(sheet, "Anjing"), "quantity": 1},
                {"material": sheet["id"], "part": part_id(sheet, "Kucing"), "quantity": 9},
            ],
        },
        400,
    )
    assert error["materials"][0].startswith("Kucing & Kawan: Only 5 left")
    assert Item.objects.count() == before
    assert stock(client, sheet) == {"Kucing": 5, "Anjing": 10}


@pytest.mark.django_db
def test_only_creations_take_materials_and_only_your_own(client, sheet):
    post(
        client,
        "/items/",
        {"kind": "consumable", "name": "x", "materials": [{"material": sheet["id"]}]},
        400,
    )
    stranger = APIClient()
    stranger.force_authenticate(User.objects.create_user(email="s@example.com"))
    response = stranger.post(
        f"{API}/items/",
        {"kind": "creation", "name": "y", "materials": [{"material": sheet["id"], "quantity": 1}]},
        format="json",
    )
    assert response.status_code == 400
    assert response.json()["materials"] == ["One of the materials doesn't exist."]


# ------------------------------------------------------------------- wishlist ----


@pytest.mark.django_db
def test_wishlist_items_become_owned_when_bought(client, journal):
    wanted = post(
        client, "/items/", {"kind": "consumable", "name": "Washi emas", "status": "wanted"}
    )
    assert wanted["status"] == "wanted"
    use(client, journal, wanted, quantity=1, status=400)  # not owned yet

    post(client, f"/items/{wanted['id']}/lots/", {"units": 2, "place": "Toko B"})
    bought = get(client, f"/items/{wanted['id']}/")
    assert bought["status"] == "active"
    assert stock(client, wanted) == {"": 2}
    change = next(e for e in history(client, wanted) if e["type"] == "updated")
    assert change["payload"]["changes"]["status"] == {"old": "wanted", "new": "active"}


@pytest.mark.django_db
def test_something_owned_can_be_bought_again(client, sheet, journal):
    def wishlist() -> list[str]:
        return [i["name"] for i in get(client, "/items/?wishlist=true")["results"]]

    post(client, "/items/", {"kind": "durable", "name": "Pena", "status": "wanted"})
    assert patch(client, f"/items/{sheet['id']}/", {"buy_again": True})["status"] == "active"
    assert sorted(wishlist()) == ["Kucing & Kawan", "Pena"]
    post(client, f"/items/{sheet['id']}/lots/", {"units": 1})
    assert get(client, f"/items/{sheet['id']}/")["buy_again"] is False
    assert wishlist() == ["Pena"]
    patch(client, f"/items/{journal['id']}/", {"buy_again": True}, 400)


@pytest.mark.django_db
def test_materials_say_when_they_run_out_at_the_pace_they_are_used(client, journal):
    def washi(name: str, units: int, *used: tuple[int, int]) -> dict:
        """`used`: how many days ago, how much."""
        item = post(client, "/items/", {"kind": "consumable", "name": name})
        post(client, f"/items/{item['id']}/lots/", {"units": units})
        for days, quantity in used:
            at = (timezone.now() - dt.timedelta(days=days)).isoformat()
            use(client, journal, item, quantity=quantity, occurred_at=at)
        return item

    low = washi("Emas", 40, (60, 15), (30, 10), (1, 5))  # half a unit a day, 10 left
    washi("Banyak", 400, (60, 15), (30, 15))
    washi("Sekali", 10, (3, 9))
    washi("Dulu", 10, (200, 5), (180, 4))
    listed = {i["name"]: i["days_left"] for i in get(client, "/items/")["results"]}
    assert listed == {
        "Emas": 20,
        "Banyak": None,
        "Sekali": None,
        "Dulu": None,
        "Jurnal Selasa malam": None,
    }
    assert [i["name"] for i in get(client, "/items/?low=true")["results"]] == ["Emas"]
    # A busy day or two counts as a month's worth.
    assert get(client, f"/items/{washi('Baru', 40, (1, 10), (0, 10))['id']}/")["days_left"] == 30
    post(client, f"/items/{low['id']}/lots/", {"units": 100})
    assert get(client, f"/items/{low['id']}/")["days_left"] is None


@pytest.mark.django_db
def test_list_filters_by_state(client, sheet):
    pen = post(client, "/items/", {"kind": "durable", "name": "Pena"})
    client.patch(f"{API}/items/{pen['id']}/", {"status": "broken"}, format="json")
    post(client, "/items/", {"kind": "consumable", "name": "Ingin", "status": "wanted"})

    def names(query: str) -> list[str]:
        return sorted(i["name"] for i in get(client, f"/items/?{query}")["results"])

    assert names("status=wanted") == ["Ingin"]
    assert names("retired=true") == ["Pena"]
    assert names("kind=consumable&status=active") == ["Kucing & Kawan"]


@pytest.mark.django_db
def test_inventory_is_materials_and_tools(client, sheet, journal):
    post(client, "/items/", {"kind": "durable", "name": "Pena"})

    def names(query: str) -> list[str]:
        return sorted(i["name"] for i in get(client, f"/items/?{query}")["results"])

    assert names("inventory=true") == ["Kucing & Kawan", "Pena"]
    assert names("inventory=false") == ["Jurnal Selasa malam"]
    assert names("inventory=true&status=active") == ["Kucing & Kawan", "Pena"]
    assert get(client, "/items/count/?inventory=true") == {"count": 2}
    assert get(client, "/items/count/?inventory=true&kind=durable") == {"count": 1}


@pytest.mark.django_db
def test_usable_is_what_can_go_into_a_creation_now(client, sheet, journal):
    for kind, name, status in (
        ("durable", "Pena", "active"),
        ("durable", "Pena rusak", "broken"),
        ("consumable", "Belum dibeli", "active"),
        ("consumable", "Ingin", "wanted"),
    ):
        item = post(client, "/items/", {"kind": kind, "name": name})
        if status != "active":
            client.patch(f"{API}/items/{item['id']}/", {"status": status}, format="json")

    def names(query: str) -> list[str]:
        return sorted(i["name"] for i in get(client, f"/items/?{query}")["results"])

    assert names("usable=true") == ["Kucing & Kawan", "Pena"]
    assert names("usable=true&kind=durable") == ["Pena"]
    assert "Belum dibeli" in names("usable=false")
    use(client, journal, sheet, "Kucing", 5)
    use(client, journal, sheet, "Anjing", 10)
    assert names("usable=true") == ["Pena"]


@pytest.mark.django_db
def test_creations_are_never_wanted(client):
    post(client, "/items/", {"kind": "creation", "name": "x", "status": "wanted"}, 400)


# -------------------------------------------------- status follows the stock ----


def patch(client: APIClient, url: str, data: dict[str, Any], status: int = 200) -> dict[str, Any]:
    response = client.patch(f"{API}{url}", data, format="json")
    assert response.status_code == status, response.json()
    return response.json()


def status_of(item: dict[str, Any]) -> str:
    return Item.objects.get(pk=item["id"]).status


@pytest.mark.django_db
def test_a_consumable_is_used_up_when_its_last_unit_goes_and_back_when_restocked(
    client, sheet, journal
):
    use(client, journal, sheet, "Kucing", 5)
    assert status_of(sheet) == "active"  # the dogs are still there
    last = use(client, journal, sheet, "Anjing", 10)
    assert status_of(sheet) == "used_up"
    event = history(client, sheet)[0]
    assert (event["type"], event["payload"]) == (
        "updated",
        {"automatic": True, "changes": {"status": {"old": "active", "new": "used_up"}}},
    )

    post(client, f"/usages/{last['id']}/reverse/", {}, 200)  # peeled off again
    assert status_of(sheet) == "active"
    use(client, journal, sheet, "Anjing", 10)
    assert status_of(sheet) == "used_up"
    post(client, f"/items/{sheet['id']}/lots/", {"units": 1})  # bought again
    assert status_of(sheet) == "active"
    use(client, journal, sheet, "Kucing", 1)  # and usable again


@pytest.mark.django_db
def test_status_set_by_hand_is_not_undone_by_taking_stock(client, sheet):
    patch(client, f"/items/{sheet['id']}/", {"status": "used_up"})  # threw the rest away
    kucing = part_id(sheet, "Kucing")
    post(client, f"/items/{sheet['id']}/adjustments/", {"part": kucing, "delta": -1}, 200)
    assert status_of(sheet) == "used_up"

    patch(client, f"/items/{sheet['id']}/", {"status": "lost"})
    post(client, f"/items/{sheet['id']}/lots/", {"units": 1})
    assert status_of(sheet) == "lost"  # only used up comes back by itself


@pytest.mark.django_db
def test_correcting_stock_to_zero_and_back_moves_the_status(client, sheet):
    for name, quantity in (("Kucing", 5), ("Anjing", 10)):
        post(
            client,
            f"/items/{sheet['id']}/adjustments/",
            {"part": part_id(sheet, name), "delta": -quantity, "reason": "lost"},
            200,
        )
    assert status_of(sheet) == "used_up"
    post(
        client,
        f"/items/{sheet['id']}/adjustments/",
        {"part": part_id(sheet, "Kucing"), "delta": 2},
        200,
    )
    assert status_of(sheet) == "active"


@pytest.mark.django_db
def test_only_items_never_bought_can_go_on_the_wishlist(client, sheet, journal):
    error = patch(client, f"/items/{journal['id']}/", {"status": "wanted"}, 400)
    assert "wishlist" in error["status"][0]
    error = patch(client, f"/items/{sheet['id']}/", {"status": "wanted"}, 400)
    assert "already bought" in error["status"][0]

    pen = post(client, "/items/", {"kind": "durable", "name": "Pena emas"})
    assert patch(client, f"/items/{pen['id']}/", {"status": "wanted"})["status"] == "wanted"


@pytest.mark.django_db
def test_a_purchase_without_a_date_counts_from_when_it_was_recorded(client, journal):
    washi = post(client, "/items/", {"kind": "consumable", "name": "Washi"})
    undated = post(client, f"/items/{washi['id']}/lots/", {"units": 1})
    today = timezone.localdate().isoformat()
    post(client, f"/items/{washi['id']}/lots/", {"units": 1, "acquired_on": today})
    washi = get(client, f"/items/{washi['id']}/")
    usage = use(client, journal, washi, quantity=1)
    assert usage["lots"] == [{"lot": undated["id"], "quantity": 1}]


@pytest.mark.django_db
def test_a_creations_stock_cannot_be_corrected(client, journal):
    detail = get(client, f"/items/{journal['id']}/")
    error = post(
        client,
        f"/items/{journal['id']}/adjustments/",
        {"part": detail["parts"][0]["id"], "delta": 2},
        400,
    )
    assert "exactly once" in str(error)
    assert stock(client, journal) == {"": 1}


@pytest.mark.django_db
def test_consumables_that_already_ran_out_are_marked_used_up_once(client, sheet, journal):
    from django.apps import apps as registry

    migration = importlib.import_module(
        "apps.collection.migrations.0010_mark_empty_consumables_used_up"
    )
    use(client, journal, sheet, "Kucing", 5)
    use(client, journal, sheet, "Anjing", 10)
    Item.objects.filter(pk=sheet["id"]).update(status="active")  # as before b9701dd
    half = post(client, "/items/", {"kind": "consumable", "name": "Washi"})
    post(client, f"/items/{half['id']}/lots/", {"units": 1})
    uncounted = post(client, "/items/", {"kind": "consumable", "name": "Kertas"})

    migration.mark_used_up(registry, None)
    migration.mark_used_up(registry, None)  # running again changes nothing

    assert [status_of(i) for i in (sheet, half, uncounted)] == ["used_up", "active", "active"]
    automatic = [e for e in history(client, sheet) if e["payload"].get("automatic")]
    assert len(automatic) == 2  # the service's, then the migration's


@pytest.mark.django_db
def test_a_usage_shows_the_materials_picture(client, sheet, journal):
    used = use(client, journal, sheet, "Kucing", 1)
    assert (used["material"]["unit"], used["material"]["thumbnail"]) == (sheet["unit"], None)

    photo = upload(client, sheet)
    listed = get(client, f"/items/{journal['id']}/materials/")["results"][0]
    assert listed["material"]["thumbnail"] == photo["thumbnail"]
    assert listed["material"]["thumbnail"].startswith("http")
    assert listed["creation"]["thumbnail"] is None
