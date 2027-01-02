"""Everything someone keeps, to take along."""

import datetime as dt
from typing import Any

import pytest
from django.utils import timezone
from rest_framework.test import APIClient

from apps.collection.models import Item, ItemPhoto, Lot, Usage
from apps.export.tables import TABLES
from apps.live.models import LiveSession, LiveUpdate
from apps.sound.models import Share
from tests.test_feed import call, client_for, creation
from tests.test_hundreds import Hoard

EXPORT = "/api/v1/export/"


def everything(client: APIClient) -> tuple[dict[str, list[dict[str, str]]], dict[str, str], int]:
    """As the app does it: asked for until there's nothing more."""
    tables: dict[str, list[dict[str, str]]] = {}
    files: dict[str, str] = {}
    after, asked, total = "", 0, None
    while after is not None:
        part = call(client, "get", f"{EXPORT}?after={after}")
        assert len(part["rows"]) <= 100
        assert all(len(row) == len(part["columns"]) for row in part["rows"])
        assert all(isinstance(cell, str) for row in part["rows"] for cell in row)
        rows = [dict(zip(part["columns"], row, strict=True)) for row in part["rows"]]
        tables.setdefault(part["table"], []).extend(rows)
        for file in part["files"]:
            assert file["path"] not in files
            files[file["path"]] = file["url"]
        if total is None:
            total = part["total"]
        else:
            assert part["total"] is None
        after, asked = part["next"], asked + 1
    assert total == sum(len(rows) for rows in tables.values())
    return tables, files, asked


@pytest.mark.django_db
def test_all_of_mine_and_nothing_of_others(settings):
    settings.PRO_FOR_SALE = False
    hoard = Hoard()
    hoard.more(70)
    client = APIClient()
    client.force_authenticate(hoard.me)
    tables, files, asked = everything(client)
    assert [*tables] == [*TABLES]
    assert asked < 40

    mine = Item.objects.filter(owner=hoard.me)
    assert len(tables["creations"]) == mine.filter(kind__in=Item.MADE).count() > 100
    assert len({row["id"] for row in tables["creations"]}) == len(tables["creations"])
    assert len(tables["materials"]) == mine.exclude(kind__in=Item.MADE).count()
    assert len(tables["purchases"]) == Lot.objects.filter(item__owner=hoard.me).count()
    assert len(tables["used"]) == Usage.objects.filter(creation__owner=hoard.me).count()
    photos = ItemPhoto.objects.filter(item__owner=hoard.me).count()
    assert len(tables["photos"]) == photos
    assert {row["file"] for row in tables["photos"]} <= files.keys()
    assert all(url.startswith("http://testserver/") for url in files.values())
    moments = LiveUpdate.objects.filter(session__owner=hoard.me).count()
    assert len(tables["moments"]) == moments
    sounds = Share.objects.filter(owner=hoard.me).count()
    assert len(tables["sounds"]) == sounds > 0
    # These sessions share no photo with their creation.
    assert len(files) == photos + moments + sounds

    [me] = tables["profile"]
    assert (me["name"], me["handle"], me["email"]) == ("me", "me", "me@example.com")
    assert {row["maker"] for row in tables["collected"]} == {"@ana"}
    words = " ".join(cell for rows in tables.values() for row in rows for cell in row.values())
    assert "ana@example.com" not in words


@pytest.mark.django_db
def test_what_the_cells_say(db):
    client = client_for("ana@example.com", "ana", name="Ana")
    page = creation(client, "Trip: day 1/2?")
    item = Item.objects.get(pk=page["id"])
    ItemPhoto.objects.create(item=item, image="collection/0123456789abcdef.jpg", caption="Sea")
    washi = Item.objects.create(owner=client.user, kind="consumable", name="=Washi", unit="roll")  # type: ignore[attr-defined]
    washi.tags.add("blue", "sea")
    Lot.objects.create(
        item=washi,
        units=2,
        unit_price="15000.00",
        currency="IDR",
        acquired_on=dt.date(2026, 12, 3),
        place="Shop, by the sea",
    )
    gone = creation(client, "Thrown away")
    Item.objects.filter(pk=gone["id"]).update(archived_at=timezone.now())
    now = dt.datetime(2026, 12, 29, 3, 4, 5, tzinfo=dt.UTC)
    session = LiveSession.objects.create(owner=client.user, creation=item, ended_at=now, minutes=7)  # type: ignore[attr-defined]
    LiveSession.objects.filter(pk=session.pk).update(started_at=now)
    for name in ("collection/0123456789abcdef.jpg", "live/fedcba9876543210.jpg", ""):
        LiveUpdate.objects.create(session=session, image=name, note=name or "Only words")

    tables, files, _asked = everything(client)
    assert [row["name"] for row in tables["creations"]] == ["Trip: day 1/2?"]
    [row] = tables["materials"]
    assert sorted(row["tags"].split()) == ["#blue", "#sea"]
    assert (row["name"], row["buy_again"], row["left"]) == ("=Washi", "no", "")
    [row] = tables["purchases"]
    assert (row["date"], row["unit_price"], row["place"]) == (
        "2026-12-03",
        "15000",
        "Shop, by the sea",
    )
    [row] = tables["live"]
    assert (row["began"], row["minutes"]) == ("2026-12-29T03:04:05Z", "7")
    # A photo of the session that's on the creation too is there once.
    photo = "photos/Trip day 1 2/001-abcdef.jpg"
    other = "photos/Trip day 1 2/live-543210.jpg"
    assert sorted(files) == [photo, other]
    assert [row["file"] for row in tables["moments"]] == [photo, other, ""]


@pytest.mark.django_db
@pytest.mark.parametrize(
    "after", ["nonsense", "photos.x", "photos.7", f"photos.{'9' * 50}", "used.²", "liked.²", "."]
)
def test_an_odd_place_is_refused(after: str):
    client = client_for("ana@example.com", "ana", name="Ana")
    assert "after" in call(client, "get", f"{EXPORT}?after={after}", status=400)
    # As good as after the last one.
    assert call(client, "get", f"{EXPORT}?after=liked.{'9' * 50}")["rows"] == []


@pytest.mark.django_db
def test_only_who_is_signed_in(client: Any):
    assert client.get(EXPORT).status_code == 401


def test_who_i_chose_and_my_groups_but_not_who_others_did(db):
    ana = client_for("ana@example.com", "ana", name="Ana")
    budi = client_for("budi@example.com", "budi", name="Budi")
    client_for("cici@example.com", "cici", name="Cici")
    page = creation(ana, "Our page", visibility="selected")
    guests = f"/api/v1/people/guests/{page['id']}/"
    call(ana, "patch", guests, {"add": ["budi", "cici"]})
    call(ana, "patch", guests, {"take_off": ["cici"]})
    call(ana, "post", "/api/v1/people/circles/", {"name": "Club", "add": ["budi", "cici"]}, 201)
    tables, _files, _asked = everything(ana)
    [row] = tables["chosen_people"]
    assert (row["creation"], row["maker"]) == ("Our page", "@budi")
    assert sorted((row["name"], row["maker"]) for row in tables["groups"]) == [
        ("Club", "@budi"),
        ("Club", "@cici"),
    ]
    tables, _files, _asked = everything(budi)
    assert tables["chosen_people"] == tables["groups"] == []
