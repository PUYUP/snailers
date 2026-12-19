"""Live sessions: start a draft creation, follow along, finish to publish."""

import io

import pytest
from django.core.files.storage import default_storage
from django.core.files.uploadedfile import SimpleUploadedFile
from PIL import Image
from rest_framework.test import APIClient

from apps.live.models import LiveUpdate
from tests.test_auth_flow import PASSWORD
from tests.test_feed import COLLECTION, FEED, call, client_for, feed_names

LIVE = "/api/v1/live"


def photo() -> SimpleUploadedFile:
    buffer = io.BytesIO()
    Image.new("RGB", (400, 300), "teal").save(buffer, "JPEG")
    return SimpleUploadedFile("live.jpg", buffer.getvalue(), content_type="image/jpeg")


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def start(client: APIClient, name: str = "Tuesday page", **extra) -> dict:
    return call(client, "post", f"{LIVE}/", {"name": name, **extra}, 201)


def names(client: APIClient, state: str = "now") -> list[str]:
    return [s["name"] for s in call(client, "get", f"{LIVE}/?state={state}")]


@pytest.mark.django_db
def test_starting_makes_a_draft_that_is_not_in_the_feed_yet(ana, budi):
    session = start(ana)
    assert session["is_live"] is True
    assert session["mine"] is True
    assert feed_names(budi) == []
    drafts = call(ana, "get", f"{COLLECTION}/items/?draft=true")["results"]
    assert [d["id"] for d in drafts] == [session["creation_id"]]
    assert drafts[0]["published_at"] is None
    call(ana, "post", f"{LIVE}/", {"name": "Another"}, 400)  # one at a time


@pytest.mark.django_db
def test_status_photos_and_notes_build_the_timeline(ana, budi):
    session = start(ana)
    url = f"{LIVE}/{session['id']}"
    assert call(ana, "patch", f"{url}/", {"status": "gluing washi"})["status"] == "gluing washi"
    response = ana.post(
        f"{url}/updates/", {"image": photo(), "note": "base layer"}, format="multipart"
    )
    assert response.status_code == 201, response.content
    call(ana, "post", f"{url}/updates/", {"note": "drying"}, 201)
    call(ana, "post", f"{url}/updates/", {}, 400)  # nothing to add

    timeline = call(budi, "get", f"{url}/")["timeline"]
    assert [(e["kind"], e["note"]) for e in timeline] == [
        ("update", "base layer"),
        ("update", "drying"),
    ]
    with Image.open(LiveUpdate.objects.exclude(image="").get().image) as image:
        assert image.size == (400, 300)  # not cropped
    assert APIClient().get(timeline[0]["thumbnail"]).status_code == 200
    assert [e["aspect_ratio"] for e in timeline] == [pytest.approx(4 / 3), None]

    call(budi, "patch", f"{url}/", {"status": "hijack"}, 403)
    call(budi, "post", f"{url}/finish/", status=403)


@pytest.mark.django_db
def test_materials_used_while_live_show_up_but_private_ones_stay_nameless(ana, budi):
    session = start(ana)
    washi = call(
        ana,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "consumable", "name": "Gold washi", "visibility": "public"},
        201,
    )
    secret = call(
        ana, "post", f"{COLLECTION}/items/", {"kind": "consumable", "name": "18+ sticker"}, 201
    )
    for item in (washi, secret):
        call(ana, "post", f"{COLLECTION}/items/{item['id']}/lots/", {"units": 2}, 201)
        call(
            ana,
            "post",
            f"{COLLECTION}/usages/",
            {"creation": session["creation_id"], "material": item["id"], "quantity": 1},
            201,
        )

    others = call(budi, "get", f"{LIVE}/{session['id']}/")
    assert [(e["material_name"], e["quantity"]) for e in others["timeline"]] == [
        ("Gold washi", 1),
        (None, 1),
    ]
    assert others["materials_used"] == 2
    mine = call(ana, "get", f"{LIVE}/{session['id']}/")
    assert [e["material_name"] for e in mine["timeline"]] == ["Gold washi", "18+ sticker"]


@pytest.mark.django_db
def test_who_sees_which_sessions(ana, budi):
    public = start(ana, "Public page")
    unlisted = start(budi, "Link page", visibility="unlisted")
    carla = client_for("carla@example.com", "carla")
    private = start(carla, "Private page", visibility="private")

    assert names(budi) == ["Public page"]  # only public ones are listed
    call(ana, "get", f"{LIVE}/{unlisted['id']}/")  # but unlisted opens by link
    call(ana, "get", f"{LIVE}/{private['id']}/", status=404)
    assert call(carla, "get", f"{LIVE}/{private['id']}/")["mine"] is True

    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert names(budi) == []
    call(budi, "get", f"{LIVE}/{public['id']}/", status=404)


@pytest.mark.django_db
def test_finishing_publishes_with_the_last_timeline_photo_as_cover(ana, budi):
    session = start(ana, "Wednesday page", sensitive=True)
    ana.post(
        f"{LIVE}/{session['id']}/updates/", {"image": photo(), "note": "done!"}, format="multipart"
    )
    finished = call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    assert (finished["is_live"], finished["finished"]) == (False, True)

    card = call(budi, "get", f"{FEED}/")["results"][0]
    assert (card["name"], card["sensitive"], len(card["photos"])) == ("Wednesday page", True, 1)
    assert names(budi) == []
    assert names(budi, "recent") == ["Wednesday page"]
    assert call(ana, "get", f"{LIVE}/mine/")[0]["finished"] is True
    call(ana, "post", f"{LIVE}/{session['id']}/finish/", status=400)  # already ended
    start(ana, "Next one")  # free to go live again


@pytest.mark.django_db
def test_cancelling_keeps_the_draft(ana, budi):
    session = start(ana)
    call(ana, "post", f"{LIVE}/{session['id']}/cancel/")
    assert feed_names(budi) == []
    drafts = call(ana, "get", f"{COLLECTION}/items/?draft=true")["results"]
    assert [d["id"] for d in drafts] == [session["creation_id"]]
    assert call(ana, "get", f"{COLLECTION}/items/?draft=false&kind=creation")["results"] == []


@pytest.mark.django_db
def test_account_erasure_takes_timeline_photos(ana, django_capture_on_commit_callbacks):
    session = start(ana)
    ana.post(f"{LIVE}/{session['id']}/updates/", {"image": photo()}, format="multipart")
    name = LiveUpdate.objects.get().image.name or ""
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not LiveUpdate.objects.exists()
    assert not default_storage.exists(name)
