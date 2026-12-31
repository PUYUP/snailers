"""Public profiles, the feed, reactions, moderation and blocking."""

import io
from datetime import timedelta
from typing import Any

import pytest
from allauth.account.models import EmailAddress
from django.core.files.storage import default_storage
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import Client
from django.urls import reverse
from django.utils import timezone
from PIL import Image
from rest_framework.exceptions import ValidationError
from rest_framework.test import APIClient

from apps.collection import services
from apps.collection.models import Item, ItemEvent
from apps.feed import services as feed
from apps.feed.api.v1.views import ReportThrottle
from apps.feed.models import Block, Like, QuietTag, Report
from apps.users.models import Profile, User
from tests.device import uploaded
from tests.test_auth_flow import AUTH, PASSWORD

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


@pytest.mark.parametrize(
    "handle",
    [
        "snailog",
        "snalog",
        "snailoger",
        "snailogger",
        "snail_log",
        "sn.ai.log",
        "snai1og",
        "sna11og",
        "snail0g",
        "snaiog",
        "snailog.official",
        "real_snailog",
        "snailog123",
        "snalog88",
        "snalog.id",
        "snalogofficial",
        "snialog",
        "snaillog",
        "snailstamp",
        "mysnailog",
        "support",
        "official",
    ],
)
def test_nobody_can_pass_for_the_app(ana, handle):
    error = call(ana, "patch", "/api/v1/users/me/profile/", {"handle": handle}, 400)
    assert error["handle"] == ["That handle is reserved."]


@pytest.mark.parametrize(
    "handle",
    [
        "snailmaker",
        "snail_lover",
        "snailovers",
        "snail88",
        "sailor",
        "analog",
        "daily_log",
        "travelog",
    ],
)
def test_a_name_with_a_snail_in_it_is_fine(ana, handle):
    profile = call(ana, "patch", "/api/v1/users/me/profile/", {"handle": handle})
    assert profile["handle"] == handle


def test_who_has_such_a_name_keeps_it_and_the_team_can_take_one(ana):
    mine = Profile.objects.get(handle="ana")
    Profile.objects.filter(pk=mine.pk).update(handle="snailoger")
    path = "/api/v1/users/me/profile/"
    assert call(ana, "patch", path, {"handle": "snailoger", "bio": "x"})["bio"] == "x"
    call(ana, "patch", path, {"handle": "snailogers"}, 400)
    type(mine.user).objects.filter(pk=mine.pk).update(is_staff=True)
    assert call(ana, "patch", path, {"handle": "snailog"})["handle"] == "snailog"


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
    call(ana, "delete", "/api/v1/users/me/profile/avatar/", status=204)
    assert call(ana, "get", "/api/v1/users/me/profile/")["avatar"] is None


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

    call(budi, "delete", f"{url}/like/", status=204)
    call(budi, "delete", f"{url}/collect/", status=204)
    state = call(budi, "get", f"{url}/")
    assert (state["like_count"], state["liked"]) == (0, False)
    assert (state["collect_count"], state["collected"]) == (0, False)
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


REPORTS = f"{FEED}/reports/"


@pytest.mark.django_db
def test_what_i_reported_and_what_came_of_it(ana, budi):
    page, gear = creation(ana, "Ana's page"), creation(ana, "Fine page")
    call(budi, "post", f"{FEED}/{page['id']}/report/", {"reason": "spam"}, 204)
    call(budi, "post", f"{FEED}/{gear['id']}/report/", {"reason": "other"}, 204)
    for reason in ("spam", "impersonation"):  # the second changes the first
        call(budi, "post", f"{FEED}/authors/ana/report/", {"reason": reason}, 204)
    call(ana, "post", f"{FEED}/authors/ana/report/", {"reason": "spam"}, 400)

    def mine() -> list[tuple[str, str, str, str]]:
        reports = call(budi, "get", REPORTS)["results"]
        return [(r["about"], r["subject"], r["handle"], r["state"]) for r in reports]

    assert mine() == [
        ("person", "Ana", "ana", "open"),
        ("creation", "Fine page", "ana", "open"),
        ("creation", "Ana's page", "ana", "open"),
    ]
    assert call(ana, "get", REPORTS)["results"] == []  # nobody learns who reported them

    moderator = User.objects.create_user(email="mod@example.com", is_staff=True)
    feed.act_on(Report.objects.filter(item=page["id"]), moderator)
    feed.dismiss(Report.objects.exclude(item=page["id"]))
    # The name it had then, whatever it's called now.
    Item.objects.filter(pk=page["id"]).update(name="Something private")
    assert [(subject, state) for _, subject, _, state in mine()] == [
        ("Ana", "kept"),
        ("Fine page", "kept"),
        ("Ana's page", "removed"),
    ]


@pytest.mark.django_db
def test_a_decision_settles_every_report_of_the_same(ana, budi):
    cici = client_for("cici@example.com", "cici")
    page = creation(ana, "Page")
    for someone in (budi, cici):
        call(someone, "post", f"{FEED}/{page['id']}/report/", {"reason": "spam"}, 204)
    call(cici, "post", f"{FEED}/authors/ana/report/", {"reason": "spam"}, 204)
    feed.dismiss(Report.objects.filter(user=budi.user))
    assert Report.objects.filter(outcome="kept").count() == 2
    assert Report.objects.get(resolved_at=None).item is None  # Ana herself: another matter


@pytest.mark.django_db
def test_a_suspended_person_is_gone_and_can_come_back(ana, budi):
    creation(ana, "Ana's page")
    call(budi, "post", f"{FEED}/authors/ana/report/", {"reason": "harassment"}, 204)
    EmailAddress.objects.create(user=ana.user, email=ana.user.email, verified=True, primary=True)

    def login() -> Any:
        credentials = {"email": ana.user.email, "password": PASSWORD}
        return APIClient().post(f"{AUTH}/auth/login", credentials, format="json")

    refresh = {"refresh_token": login().json()["meta"]["refresh_token"]}
    moderator = User.objects.create_user(email="mod@example.com", is_staff=True)
    feed.act_on(Report.objects.all(), moderator)

    assert feed_names(budi) == []
    call(budi, "get", f"{FEED}/authors/ana/", status=404)
    assert login().status_code != 200
    refreshed = APIClient().post(f"{AUTH}/tokens/refresh", refresh, format="json")
    assert refreshed.status_code != 200

    User.objects.filter(pk=ana.user.pk).update(is_active=True)
    assert feed_names(budi) == ["Ana's page"]
    with pytest.raises(ValidationError):
        feed.suspend(moderator)


@pytest.mark.django_db
def test_moderators_hear_of_a_report_once(
    ana, budi, settings, mailoutbox, django_capture_on_commit_callbacks
):
    settings.SUPPORT_EMAIL = "help@example.com"
    cici = client_for("cici@example.com", "cici")
    page = creation(ana, "Secret name")
    url = f"{FEED}/{page['id']}/report/"
    with django_capture_on_commit_callbacks(execute=True):
        call(budi, "post", url, {"reason": "spam", "note": "look"}, 204)
        call(cici, "post", url, {"reason": "spam"}, 204)
    (mail,) = mailoutbox
    assert (mail.to, mail.subject) == (
        ["help@example.com"],
        "[snailog] A creation was reported: spam",
    )
    assert "Secret name" not in mail.body
    link = mail.body.strip().splitlines()[-1].removeprefix("http://testserver")

    with django_capture_on_commit_callbacks(execute=True):
        call(budi, "post", f"{FEED}/authors/ana/report/", {"reason": "child_safety"}, 204)
    assert mailoutbox[-1].subject.startswith("[snailog] URGENT: A person")

    # The queue and the report behind the link.
    moderator = User.objects.create_superuser(email="mod@example.com", password=PASSWORD)
    admin = Client()
    admin.force_login(moderator)
    assert b"Secret name" in admin.get(link).content
    queue = reverse("admin:feed_report_changelist")
    listed = admin.get(queue)
    changelist = listed.context["cl"]
    assert (changelist.result_count, changelist.result_list[0].reason) == (3, "child_safety")
    chosen = Report.objects.filter(user__email="cici@example.com").values_list("pk", flat=True)
    admin.post(queue, {"action": "suspend_person", "_selected_action": list(chosen)})
    assert Item.objects.get(pk=page["id"]).taken_down_at
    assert not User.objects.get(pk=ana.user.pk).is_active
    assert admin.get(queue).context["cl"].result_count == 1
    assert admin.get(f"{queue}?state=all").context["cl"].result_count == 3


@pytest.mark.django_db
def test_blocking_works_both_ways(ana, budi):
    creation(ana, "Ana's page")
    creation(budi, "Budi's page")
    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)

    assert feed_names(budi) == ["Budi's page"]
    assert feed_names(ana) == ["Ana's page"]  # Budi blocked Ana: Ana doesn't see Budi either
    call(ana, "get", f"{FEED}/authors/budi/", status=404)
    assert [a["handle"] for a in call(budi, "get", f"{FEED}/authors/blocked/")] == ["ana"]
    for q, found in (("AN", ["ana"]), ("@ana", ["ana"]), ("cici", [])):
        some = call(budi, "get", f"{FEED}/authors/blocked/?q={q}")
        assert [a["handle"] for a in some] == found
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


def tags(client: APIClient, path: str = "") -> list[tuple[str, int, int]]:
    found = call(client, "get", f"{FEED}/tags/{path}")
    return [(tag["name"], tag["people"], tag["posts"]) for tag in found]


@pytest.mark.django_db
def test_busy_hashtags_count_people_and_leave_out_what_isnt_for_everyone(ana, budi):
    for n in range(3):
        creation(ana, f"Mine {n}", tags=["me"])
    creation(ana, "Rain", tags=["#Hujan", "washi"])
    creation(budi, "Rain too", tags=["hujan"])
    creation(ana, "Secret", visibility="private", tags=["secret"])
    creation(ana, "Bare", sensitive=True, tags=["bare"])
    creation(ana, "Rude", tags=["rude", "washi"])
    QuietTag.objects.create(name="#Rude")
    old = creation(ana, "Last year", tags=["old"])
    Item.objects.filter(pk=old["id"]).update(published_at=timezone.now() - timedelta(days=30))

    # Used by two people, before the one used most by one.
    assert tags(budi) == [("hujan", 2, 2), ("me", 1, 3), ("washi", 1, 2)]
    assert tags(budi, "?q=%23OL") == [("old", 1, 1)]
    assert tags(budi, "?q=ru") == tags(budi, "?q=se") == []
    # Nor from who isn't there for me.
    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert tags(budi) == [("hujan", 1, 1)]


@pytest.mark.django_db
def test_following_hashtags_and_people_makes_a_feed(ana, budi):
    creation(ana, "Rain", tags=["hujan", "washi"])
    creation(ana, "Sun", tags=["cerah"])
    assert feed_names(budi, "?following=true") == []

    seen = call(budi, "post", f"{FEED}/tags/%23Hujan/follow/")
    assert seen == {"name": "hujan", "people": 1, "posts": 1, "followers": 1, "following": True}
    call(budi, "post", f"{FEED}/tags/hujan/follow/")
    call(budi, "post", f"{FEED}/tags/手帳/follow/")
    assert feed_names(budi, "?following=true") == ["Rain"]
    # Also those nobody uses.
    assert tags(budi, "?mine=true") == [("手帳", 0, 0), ("hujan", 1, 1)]
    assert tags(budi, "?mine=true&q=%23HU") == [("hujan", 1, 1)]
    assert tags(budi, "?mine=true&q=cerah") == []
    assert call(ana, "get", f"{FEED}/tags/hujan/")["following"] is False

    # Once, though it's there for two reasons.
    call(budi, "post", f"{FEED}/tags/washi/follow/")
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    assert feed_names(budi, "?following=true") == ["Sun", "Rain"]

    call(budi, "delete", f"{FEED}/authors/ana/follow/", status=204)
    call(budi, "delete", f"{FEED}/tags/hujan/follow/", status=204)
    call(budi, "delete", f"{FEED}/tags/washi/follow/", status=204)
    assert call(budi, "get", f"{FEED}/tags/washi/")["following"] is False
    assert feed_names(budi, "?following=true") == []


@pytest.mark.django_db
def test_nobody_follows_hashtags_without_end(ana, monkeypatch):
    monkeypatch.setattr(feed, "MOST_TAGS", 1)
    call(ana, "post", f"{FEED}/tags/one/follow/")
    call(ana, "post", f"{FEED}/tags/one/follow/")
    call(ana, "post", f"{FEED}/tags/two/follow/", status=400)
    call(ana, "post", f"{FEED}/tags/{'x' * 101}/follow/", status=404)


@pytest.mark.django_db
def test_moderators_are_not_flooded(ana, budi, settings, monkeypatch):
    """A mail goes out for each: no more of them in an hour than anybody means."""
    monkeypatch.setitem(ReportThrottle.THROTTLE_RATES, "reports", "3/hour")
    page = creation(ana, "Tuesday page")
    pages = [creation(ana, f"Page {n}") for n in range(3)]
    for one in pages:
        call(budi, "post", f"{FEED}/{one['id']}/report/", {"reason": "spam"}, 204)
    call(budi, "post", f"{FEED}/{page['id']}/report/", {"reason": "spam"}, 429)
    call(budi, "post", f"{FEED}/authors/ana/report/", {"reason": "spam"}, 429)
