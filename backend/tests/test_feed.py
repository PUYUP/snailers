"""Public profiles, the feed, reactions, moderation and blocking."""

import io
from typing import Any

import pytest
from django.core.files.storage import default_storage
from django.core.files.uploadedfile import SimpleUploadedFile
from PIL import Image
from rest_framework.test import APIClient

from apps.collection import services
from apps.collection.models import Item, ItemEvent
from apps.feed.models import Block, Like, Report
from apps.users.models import Profile, User
from tests.device import uploaded
from tests.test_auth_flow import PASSWORD

COLLECTION = "/api/v1/collection"
FEED = "/api/v1/feed"


def client_for(email: str, handle: str | None = None, name: str = "") -> APIClient:
    user = User.objects.create_user(email=email, password=PASSWORD, name=name)
    if handle:
        Profile.objects.create(user=user, handle=handle)
    client = APIClient()
    client.force_authenticate(user)
    client.user = user  # type: ignore[attr-defined]
    return client


def call(client: APIClient, method: str, url: str, data: Any = None, status: int = 200) -> Any:
    response = getattr(client, method)(url, data, format="json")
    assert response.status_code == status, response.content
    return response.json() if response.content else None


def creation(client: APIClient, name: str, visibility: str = "public", **extra: Any) -> dict:
    return call(
        client,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "creation", "name": name, "visibility": visibility, **extra},
        201,
    )


def feed_names(client: APIClient, query: str = "") -> list[str]:
    return [item["name"] for item in call(client, "get", f"{FEED}/{query}")["results"]]


def png(size: tuple[int, int] = (300, 200)) -> SimpleUploadedFile:
    buffer = io.BytesIO()
    Image.new("RGB", size, "pink").save(buffer, "PNG")
    return SimpleUploadedFile("me.png", buffer.getvalue(), content_type="image/png")


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


# ---------------------------------------------------------------------- profiles ----


@pytest.mark.django_db
def test_profile_handle_rules(ana):
    profile = call(ana, "patch", "/api/v1/users/me/profile/", {"handle": "@Ana.Journal"})
    assert profile["handle"] == "ana.journal"
    assert "email" not in profile
    for bad in ["ab", "-ana", "ana!", "ana_", "admin"]:
        call(ana, "patch", "/api/v1/users/me/profile/", {"handle": bad}, 400)
    other = client_for("x@example.com")
    error = call(other, "patch", "/api/v1/users/me/profile/", {"handle": "ANA.journal"}, 400)
    assert error["handle"] == ["That handle is taken."]


@pytest.mark.django_db
def test_profile_name_bio_and_square_avatar(ana):
    profile = call(ana, "patch", "/api/v1/users/me/profile/", {"name": "Ana P.", "bio": "washi!"})
    assert (profile["name"], profile["bio"], profile["avatar"]) == ("Ana P.", "washi!", None)
    response = ana.post(
        "/api/v1/users/me/profile/avatar/", {"photo": uploaded(ana, png((300, 300)))}, format="json"
    )
    assert response.status_code == 200, response.content
    avatar = Profile.objects.get(user=ana.user).avatar
    with Image.open(avatar) as image:
        assert image.size == (300, 300)
    assert APIClient().get(response.json()["avatar"]).status_code == 200  # signed URL
    assert call(ana, "delete", "/api/v1/users/me/profile/avatar/")["avatar"] is None


# -------------------------------------------------------------------------- feed ----


@pytest.mark.django_db
def test_feed_shows_only_public_published_creations(ana, budi):
    creation(ana, "Public page")
    creation(ana, "Link only", visibility="unlisted")
    creation(ana, "Private page", visibility="private")
    call(
        ana,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "durable", "name": "Pen", "visibility": "public"},
        201,
    )
    archived = creation(ana, "Archived page")
    call(ana, "patch", f"{COLLECTION}/items/{archived['id']}/", {"archived": True})

    assert feed_names(budi) == ["Public page"]
    card = call(budi, "get", f"{FEED}/")["results"][0]
    assert card["author"] == {"handle": "ana", "name": "Ana", "avatar": None}
    assert "email" not in str(card)


@pytest.mark.django_db
def test_feed_card_lists_shared_materials_then_tools_and_counts_private_ones(ana, budi):
    def item(kind: str, name: str, visibility: str) -> dict:
        made = call(
            ana,
            "post",
            f"{COLLECTION}/items/",
            {"kind": kind, "name": name, "visibility": visibility},
            201,
        )
        if kind == "consumable":
            call(ana, "post", f"{COLLECTION}/items/{made['id']}/lots/", {"units": 3}, 201)
        return made

    pen = item("durable", "Gel pen", "public")
    washi = item("consumable", "Gold washi", "public")
    secret = item("consumable", "18+ sticker", "private")
    creation(
        ana,
        "Tuesday",
        sensitive=True,
        materials=[
            {"material": pen["id"]},
            {"material": washi["id"], "quantity": 2},
            {"material": secret["id"], "quantity": 1},
        ],
    )
    card = call(budi, "get", f"{FEED}/")["results"][0]
    assert [(m["name"], m["kind"], m["quantity"]) for m in card["materials"]] == [
        ("Gold washi", "consumable", 2),
        ("Gel pen", "durable", None),
    ]
    assert card["hidden_materials"] == 1
    # The use the washi's own history tells about.
    history = call(ana, "get", f"{COLLECTION}/items/{washi['id']}/history/")["results"]
    use = next(event["payload"]["usage"] for event in history if event["type"] == "used")
    assert card["materials"][0]["usage_id"] == use
    assert card["sensitive"] is True
    assert all(m["share_url"] for m in card["materials"])


@pytest.mark.django_db
def test_like_and_collect_are_idempotent_toggles(ana, budi):
    page = creation(ana, "Page")
    url = f"{FEED}/{page['id']}"
    call(budi, "post", f"{url}/like/")
    state = call(budi, "post", f"{url}/like/")  # again: still one like
    assert (state["like_count"], state["liked"]) == (1, True)
    state = call(budi, "post", f"{url}/collect/")
    assert (state["collect_count"], state["collected"]) == (1, True)

    assert [c["name"] for c in call(budi, "get", f"{FEED}/collected/")["results"]] == ["Page"]
    card = call(ana, "get", f"{FEED}/")["results"][0]
    assert (card["like_count"], card["liked"], card["collected"]) == (1, False, False)

    state = call(budi, "delete", f"{url}/like/")
    assert (state["like_count"], state["liked"]) == (0, False)
    call(budi, "post", f"{FEED}/{creation(ana, 'Private', 'private')['id']}/like/", status=404)


@pytest.mark.django_db
def test_hide_and_report(ana, budi):
    first, second = creation(ana, "First"), creation(ana, "Second")
    call(budi, "post", f"{FEED}/{first['id']}/hide/", status=204)
    call(
        budi,
        "post",
        f"{FEED}/{second['id']}/report/",
        {"reason": "unmarked_sensitive", "note": "nsfw"},
        204,
    )
    assert feed_names(budi) == []
    assert feed_names(ana) == ["Second", "First"]  # only hidden for budi
    assert Report.objects.get().reason == "unmarked_sensitive"
    call(ana, "post", f"{FEED}/{second['id']}/report/", {"reason": "spam"}, 400)  # own


@pytest.mark.django_db
def test_blocking_works_both_ways(ana, budi):
    creation(ana, "Ana's page")
    creation(budi, "Budi's page")
    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)

    assert feed_names(budi) == ["Budi's page"]
    assert feed_names(ana) == ["Ana's page"]  # Budi blocked Ana: Ana doesn't see Budi either
    call(ana, "get", f"{FEED}/authors/budi/", status=404)
    assert [a["handle"] for a in call(budi, "get", f"{FEED}/authors/blocked/")] == ["ana"]
    call(budi, "post", f"{FEED}/authors/budi/block/", status=400)

    call(budi, "delete", f"{FEED}/authors/ana/block/", status=204)
    assert feed_names(budi) == ["Budi's page", "Ana's page"]
    assert not Block.objects.exists()


@pytest.mark.django_db
def test_author_profile_and_filters(ana, budi):
    call(ana, "patch", "/api/v1/users/me/profile/", {"bio": "stickers"})
    creation(ana, "Cats", tags=["#Kucing"])
    creation(ana, "Dogs")
    creation(budi, "Budi's")

    profile = call(budi, "get", f"{FEED}/authors/@Ana/")
    assert (profile["handle"], profile["bio"], profile["creations"]) == ("ana", "stickers", 2)
    assert feed_names(budi, "?author=ana") == ["Dogs", "Cats"]
    assert feed_names(budi, "?tag=%23kucing") == ["Cats"]


@pytest.mark.django_db
def test_taken_down_creations_leave_every_public_place(ana, budi):
    page = creation(ana, "Reported page")
    moderator = User.objects.create_user(email="mod@example.com")
    services.take_down(Item.objects.get(pk=page["id"]), moderator, reason="spam")

    assert feed_names(budi) == []
    assert APIClient().get(f"/s/{page['id']}/").status_code == 404
    assert ItemEvent.objects.filter(item_id=page["id"], type="taken_down").exists()
    # The owner still has it.
    assert call(ana, "get", f"{COLLECTION}/items/{page['id']}/")["name"] == "Reported page"


@pytest.mark.django_db
def test_deleting_an_account_removes_its_reactions_and_avatar(
    ana, budi, django_capture_on_commit_callbacks
):
    page = creation(ana, "Page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    budi.post(
        "/api/v1/users/me/profile/avatar/",
        {"photo": uploaded(budi, png((300, 300)))},
        format="json",
    )
    avatar = Profile.objects.get(user=budi.user).avatar.name or ""

    with django_capture_on_commit_callbacks(execute=True):  # files go after commit
        call(budi, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not Like.objects.exists()
    assert not default_storage.exists(avatar)
