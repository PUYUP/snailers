"""Following people, notifications in every inbox, and push delivery."""

import json
from typing import Any
from unittest import mock

import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from django.utils import timezone
from rest_framework.test import APIClient

from apps.collection import services as collection
from apps.collection.models import Item, ItemPhoto
from apps.notifications import push
from apps.notifications.models import Device, Notification
from apps.notifications.services import ABOUT, REMINDERS, _types_about
from apps.users.models import User
from tests.test_auth_flow import PASSWORD
from tests.test_feed import FEED, call, client_for, creation

NOTIFICATIONS = "/api/v1/notifications"
LIVE = "/api/v1/live"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def inbox(client: APIClient, query: str = "") -> list[str]:
    return [n["text"] for n in call(client, "get", f"{NOTIFICATIONS}/{query}")["results"]]


def unread(client: APIClient) -> dict[str, Any]:
    return call(client, "get", f"{NOTIFICATIONS}/unread-count/")


# --------------------------------------------------------------------------- follow ----


@pytest.mark.django_db
def test_following_shows_on_the_profile_and_tells_them(ana, budi):
    profile = call(budi, "post", f"{FEED}/authors/ana/follow/")
    assert (profile["is_following"], profile["follower_count"]) == (True, 1)
    call(budi, "post", f"{FEED}/authors/ana/follow/")  # twice is fine
    assert inbox(ana) == ["Budi started following you"]
    [entry] = call(ana, "get", f"{NOTIFICATIONS}/")["results"]
    assert (entry["module"], entry["actor_handle"], entry["item_id"]) == (None, "budi", None)

    mine = call(ana, "get", f"{FEED}/authors/ana/")
    assert (mine["follower_count"], mine["following_count"], mine["is_following"]) == (1, 0, False)
    call(ana, "post", f"{FEED}/authors/ana/follow/", status=400)  # not yourself


@pytest.mark.django_db
def test_unfollowing_takes_back_an_unread_notice(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    call(budi, "delete", f"{FEED}/authors/ana/follow/", status=204)
    profile = call(budi, "get", f"{FEED}/authors/ana/")
    assert (profile["is_following"], profile["follower_count"]) == (False, 0)
    assert inbox(ana) == []


@pytest.mark.django_db
def test_blocking_ends_following_both_ways(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    call(ana, "post", f"{FEED}/authors/budi/follow/")
    call(ana, "post", f"{FEED}/authors/budi/block/", status=204)
    assert call(ana, "get", f"{FEED}/authors/ana/")["follower_count"] == 0
    call(ana, "post", f"{FEED}/authors/budi/follow/", status=400)


# ------------------------------------------------------------------------ reactions ----


@pytest.mark.django_db
def test_likes_and_collects_reach_the_maker_and_unlikes_take_them_back(ana, budi):
    page = creation(ana, "Tuesday page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    call(budi, "post", f"{FEED}/{page['id']}/collect/")
    call(ana, "post", f"{FEED}/{page['id']}/like/")  # my own: nothing
    assert inbox(ana) == ["Budi collected “Tuesday page”", "Budi liked “Tuesday page”"]
    entry = call(ana, "get", f"{NOTIFICATIONS}/")["results"][0]
    assert (entry["module"], entry["item_mine"], entry["read"]) == ("journaling", True, False)

    call(budi, "delete", f"{FEED}/{page['id']}/collect/", status=204)
    assert inbox(ana) == ["Budi liked “Tuesday page”"]
    call(ana, "post", f"{NOTIFICATIONS}/read/", {}, 204)
    call(budi, "delete", f"{FEED}/{page['id']}/like/", status=204)
    assert inbox(ana) == ["Budi liked “Tuesday page”"]  # already read: it stays


@pytest.mark.django_db
def test_a_takedown_tells_the_owner_why_but_not_who(ana):
    page = creation(ana, "Tuesday page")
    moderator = client_for("mod@example.com", "mod").user  # type: ignore[attr-defined]
    collection.take_down(Item.objects.get(pk=page["id"]), moderator, reason="adult, not marked")
    [entry] = call(ana, "get", f"{NOTIFICATIONS}/")["results"]
    assert entry["type"] == "taken_down"
    assert entry["actor_handle"] is None
    assert entry["text"] == (
        "“Tuesday page” was removed from public view by a moderator: adult, not marked"
    )


# ---------------------------------------------------------------- people I follow ----


@pytest.mark.django_db
def test_followers_hear_when_someone_publishes_or_goes_live_in_public(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    creation(ana, "Diary", visibility="private")
    creation(ana, "Tuesday page")
    session = call(ana, "post", f"{LIVE}/", {"name": "Wednesday page", "visibility": "public"}, 201)
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")

    assert inbox(budi) == [
        "Ana shared “Wednesday page”",
        "Ana is live: “Wednesday page”",
        "Ana shared “Tuesday page”",
    ]
    live = call(budi, "get", f"{NOTIFICATIONS}/")["results"][1]
    assert (live["type"], live["live_session_id"], live["item_mine"]) == (
        "following_went_live",
        session["id"],
        False,
    )


@pytest.mark.django_db
def test_an_inbox_of_hundreds_is_read_by_what_its_about(ana, budi):
    call(ana, "post", f"{FEED}/authors/budi/follow/")
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    page = creation(ana, "Tuesday page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    call(budi, "post", f"{FEED}/{page['id']}/collect/")
    session = call(
        budi, "post", f"{LIVE}/", {"name": "Wednesday page", "visibility": "public"}, 201
    )
    call(budi, "post", f"{LIVE}/{session['id']}/finish/")

    assert len(inbox(ana)) == 5
    assert inbox(ana, "?about=live") == ["Budi is live: “Wednesday page”"]
    assert inbox(ana, "?about=published") == ["Budi shared “Wednesday page”"]
    assert inbox(ana, "?about=reactions") == [
        "Budi collected “Tuesday page”",
        "Budi liked “Tuesday page”",
    ]
    assert len(inbox(ana, "?about=followers")) == 1
    call(ana, "post", f"{NOTIFICATIONS}/read/", {}, 204)
    assert inbox(ana, "?about=reactions&unread=true") == []
    call(ana, "get", f"{NOTIFICATIONS}/?about=cats", status=400)
    # Everything belongs to a group, but what a moderator says and our own reminders.
    grouped = {type for about in ABOUT for type in _types_about(about)}
    assert set(Notification.Type.values) - grouped == {Notification.Type.TAKEN_DOWN, *REMINDERS}


# ------------------------------------------------------------------------- inboxes ----


@pytest.mark.django_db
def test_home_has_every_notice_and_each_hobby_its_own(ana, budi):
    page = creation(ana, "Tuesday page")
    catch = creation(ana, "Morning tilapia")
    Item.objects.filter(pk=catch["id"]).update(module="fishing")
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    call(budi, "post", f"{FEED}/{catch['id']}/like/")

    assert len(inbox(ana)) == 3
    assert inbox(ana, "?module=fishing") == ["Budi liked “Morning tilapia”"]
    assert inbox(ana, "?module=journaling") == ["Budi liked “Tuesday page”"]
    assert unread(ana) == {
        "count": 3,
        "modules": [{"module": "fishing", "count": 1}, {"module": "journaling", "count": 1}],
    }

    call(ana, "post", f"{NOTIFICATIONS}/read/", {"module": "fishing"}, 204)
    assert unread(ana)["modules"] == [{"module": "journaling", "count": 1}]
    first = call(ana, "get", f"{NOTIFICATIONS}/?unread=true")["results"][0]
    call(ana, "post", f"{NOTIFICATIONS}/read/", {"ids": [first["id"]]}, 204)
    assert unread(ana)["count"] == 1
    call(ana, "post", f"{NOTIFICATIONS}/read/", {}, 204)
    assert unread(ana) == {"count": 0, "modules": []}
    assert unread(budi)["count"] == 0  # nobody reads anyone else's
    call(ana, "get", f"{NOTIFICATIONS}/?module=knitting", status=400)


# ------------------------------------------------------------------------- devices ----


@pytest.mark.django_db
def test_a_phone_receives_pushes_for_whoever_signed_in_last(ana, budi):
    call(ana, "post", f"{NOTIFICATIONS}/devices/", {"token": "t-1", "platform": "android"}, 204)
    call(budi, "post", f"{NOTIFICATIONS}/devices/", {"token": "t-1", "platform": "android"}, 204)
    assert Device.objects.get().user == budi.user
    call(ana, "post", f"{NOTIFICATIONS}/devices/unregister/", {"token": "t-1"}, 204)
    assert Device.objects.count() == 1  # not hers anymore
    call(budi, "post", f"{NOTIFICATIONS}/devices/unregister/", {"token": "t-1"}, 204)
    assert not Device.objects.exists()


@pytest.fixture
def fcm(settings):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pem = key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()
    settings.FCM_SERVICE_ACCOUNT_JSON = json.dumps(
        {"project_id": "snailog-test", "client_email": "push@example.com", "private_key": pem}
    )
    push.credentials.cache_clear()
    yield
    push.credentials.cache_clear()


@pytest.mark.django_db
def test_notifications_are_pushed_after_commit_and_dead_tokens_are_dropped(
    ana, budi, fcm, django_capture_on_commit_callbacks
):
    call(ana, "post", f"{NOTIFICATIONS}/devices/", {"token": "alive", "platform": "ios"}, 204)
    call(ana, "post", f"{NOTIFICATIONS}/devices/", {"token": "gone", "platform": "android"}, 204)
    page = creation(ana, "Tuesday page")
    sent: list[dict[str, Any]] = []

    def fake_post(url: str, data: bytes, headers: dict[str, str]) -> dict[str, Any]:
        if "oauth2" in url:
            return {"access_token": "tok", "expires_in": 3600}
        message = json.loads(data)["message"]
        if message["token"] == "gone":
            raise push.urllib.error.HTTPError(url, 404, "Not Found", None, None)  # type: ignore[arg-type]
        assert headers["Authorization"] == "Bearer tok"
        sent.append(message)
        return {"name": "projects/snailog-test/messages/1"}

    with (
        mock.patch("apps.notifications.push._post", side_effect=fake_post),
        django_capture_on_commit_callbacks(execute=True),
    ):
        call(budi, "post", f"{FEED}/{page['id']}/like/")

    [message] = sent
    assert message["notification"]["body"] == "Budi liked “Tuesday page”"
    assert message["data"]["type"] == "liked"
    assert message["data"]["item_id"] == page["id"]
    assert message["android"]["notification"]["channel_id"] == "news"
    assert list(Device.objects.values_list("token", flat=True)) == ["alive"]


@pytest.mark.django_db
def test_without_fcm_nothing_is_sent(ana, budi, django_capture_on_commit_callbacks):
    call(ana, "post", f"{NOTIFICATIONS}/devices/", {"token": "alive", "platform": "ios"}, 204)
    page = creation(ana, "Tuesday page")
    with (
        mock.patch("apps.notifications.push._post") as post,
        django_capture_on_commit_callbacks(execute=True),
    ):
        call(budi, "post", f"{FEED}/{page['id']}/like/")
    post.assert_not_called()
    assert Notification.objects.count() == 1  # still in the inbox


@pytest.mark.django_db
def test_notifications_and_devices_go_with_the_account(ana, budi):
    page = creation(ana, "Tuesday page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    call(budi, "post", f"{NOTIFICATIONS}/devices/", {"token": "t", "platform": "ios"}, 204)
    call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    call(budi, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not Notification.objects.exists()
    assert not Device.objects.exists()


# ------------------------------------------------------------------ one app per hobby ----


@pytest.mark.django_db
def test_each_app_has_its_inbox_its_hobby_and_general_notices(ana, budi):
    page = creation(ana, "Tuesday page")
    catch = creation(ana, "Morning tilapia")
    Item.objects.filter(pk=catch["id"]).update(module="fishing")
    call(budi, "post", f"{FEED}/authors/ana/follow/")  # general: no hobby
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    call(budi, "post", f"{FEED}/{catch['id']}/like/")

    ana.credentials(HTTP_X_SNAILOG_APP="fishing")
    assert inbox(ana) == ["Budi liked “Morning tilapia”", "Budi started following you"]
    assert unread(ana)["count"] == 2
    call(ana, "post", f"{NOTIFICATIONS}/read/", {}, 204)  # "all" means this app's inbox
    ana.credentials()
    assert unread(ana)["count"] == 1  # the journaling like is still unread
    assert len(inbox(ana)) == 3  # without the header: everything


@pytest.mark.django_db
def test_pushes_go_to_the_app_of_their_hobby(ana, budi, fcm, django_capture_on_commit_callbacks):
    for app, token in (("journaling", "journal-phone"), ("fishing", "catch-phone")):
        ana.credentials(HTTP_X_SNAILOG_APP=app)
        call(ana, "post", f"{NOTIFICATIONS}/devices/", {"token": token, "platform": "ios"}, 204)
    ana.credentials()
    assert dict(Device.objects.values_list("token", "app")) == {
        "journal-phone": "journaling",
        "catch-phone": "fishing",
    }
    page = creation(ana, "Tuesday page")
    sent: list[str] = []

    def fake_post(url: str, data: bytes, headers: dict[str, str]) -> dict[str, Any]:
        if "oauth2" in url:
            return {"access_token": "tok", "expires_in": 3600}
        message = json.loads(data)["message"]
        sent.append(message["token"])
        return {}

    with (
        mock.patch("apps.notifications.push._post", side_effect=fake_post),
        django_capture_on_commit_callbacks(execute=True),
    ):
        call(budi, "post", f"{FEED}/{page['id']}/like/")  # a journaling notice
        call(budi, "post", f"{FEED}/authors/ana/follow/")  # a general one
    assert sorted(sent) == ["catch-phone", "journal-phone", "journal-phone"]


@pytest.mark.django_db
@pytest.mark.parametrize(
    "gone", [{"visibility": Item.Visibility.PRIVATE}, {"taken_down_at": timezone.now()}]
)
def test_what_others_no_longer_see_isnt_told_of_either(ana, budi, gone):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    page = creation(ana, "Autumn spread")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    published = "Ana shared “Autumn spread”"
    assert inbox(budi) == [published]
    Item.objects.update(**gone)
    assert (inbox(budi), unread(budi)["count"]) == ([], 0)
    assert len(inbox(ana)) == 2  # who made it still reads what others did with it
    Item.objects.update(visibility=Item.Visibility.PUBLIC, taken_down_at=None)
    assert (inbox(budi), unread(budi)["count"]) == ([published], 1)


@pytest.mark.django_db
def test_a_notice_shows_what_it_is_about(ana, budi):
    page = Item.objects.create(
        owner=User.objects.get(email="ana@example.com"),
        kind=Item.Kind.PAGE,
        name="Digital journal",
        visibility=Item.Visibility.PUBLIC,
        published_at=timezone.now(),
    )
    ItemPhoto.objects.create(item=page, image="a.webp", thumbnail="a-small.webp")
    call(budi, "post", f"/api/v1/feed/{page.pk}/like/")
    (notice,) = call(ana, "get", f"{NOTIFICATIONS}/")["results"]
    assert notice["text"] == "Budi liked a journal page"
    assert notice["item_page"] is True
    assert notice["item_thumbnail"].startswith("http")
    Item.objects.update(sensitive=True)
    assert call(ana, "get", f"{NOTIFICATIONS}/")["results"][0]["item_thumbnail"] is None
