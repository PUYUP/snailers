"""The drawer: the materials and tools a maker shows, and what others do with them."""

import pytest
from rest_framework.test import APIClient

from apps.activity.models import Activity
from apps.collection import services
from apps.collection.models import Item
from apps.feed.models import Report
from apps.users.models import User
from tests.test_activity import ACTIVITY
from tests.test_feed import COLLECTION, FEED, call, client_for, creation


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def gear(client: APIClient, name: str, **fields) -> dict:
    data = {"kind": "durable", "name": name, **fields}
    return call(client, "post", f"{COLLECTION}/items/", data, 201)


def arrange(client: APIClient, status: int = 204, **data) -> None:
    call(client, "post", f"{COLLECTION}/items/drawer/", data, status)


def names(client: APIClient, query: str = "") -> list[str]:
    return [i["name"] for i in call(client, "get", f"{FEED}/drawer/?author=ana{query}")["results"]]


def news(client: APIClient) -> list[list[str]]:
    entries = call(client, "get", f"{ACTIVITY}/")["results"]
    return [[i["name"] for i in e["shown"]] for e in entries if e["type"] == "showed"]


@pytest.mark.django_db
def test_only_what_the_maker_picked_is_in_the_drawer(ana, budi):
    pen = gear(ana, "Teal pen", tags=["pens"])
    tape = gear(ana, "Heart washi", kind="consumable", tags=["washi"])
    gear(ana, "Diary key")
    gear(ana, "Dream pen", status="wanted", visibility="public")
    gear(ana, "By link", visibility="unlisted")
    assert names(budi) == []

    arrange(ana, add=[pen["id"], tape["id"]], favorites=[tape["id"]])
    assert sorted(names(budi)) == ["Heart washi", "Teal pen"]
    assert names(budi, "&tag=%23Pens") == ["Teal pen"]

    profile = call(budi, "get", f"{FEED}/authors/ana/")
    assert profile["drawer"] == 2
    assert [i["name"] for i in profile["favorites"]] == ["Heart washi"]
    assert profile["drawer_tags"] == [
        {"name": "pens", "count": 1},
        {"name": "washi", "count": 1},
    ]

    arrange(ana, remove=[tape["id"]])
    assert names(budi) == ["Teal pen"]
    assert call(budi, "get", f"{FEED}/authors/ana/")["favorites"] == []


@pytest.mark.django_db
def test_nobody_arranges_someone_elses_drawer(ana, budi):
    pen, page = gear(ana, "Teal pen"), creation(ana, "Page")
    arrange(budi, 400, add=[pen["id"]])
    arrange(ana, 400, add=[page["id"]])
    assert names(budi) == []


@pytest.mark.django_db
def test_one_of_them_with_its_pages_and_never_what_it_cost(ana, budi):
    pen = gear(ana, "Teal pen", visibility="public", shared_acquisition_fields=["price"])
    lot = {"unit_price": "99.00", "currency": "USD", "place": "Pen shop"}
    call(ana, "post", f"{COLLECTION}/items/{pen['id']}/lots/", lot, 201)
    used = [{"material": pen["id"]}]
    creation(ana, "Letters", materials=used)
    creation(ana, "Diary", visibility="private", materials=used)

    shown = call(budi, "get", f"{FEED}/drawer/{pen['id']}/")
    assert [p["name"] for p in shown["seen_on"]] == ["Letters"]
    assert (shown["times_used"], shown["mine"], shown["wished"]) == (2, False, False)
    assert shown["author"]["handle"] == "ana"
    assert "99.00" not in str(shown)
    assert "Pen shop" not in str(shown)

    [card] = call(budi, "get", f"{FEED}/?author=ana")["results"]
    assert [m["item_id"] for m in card["materials"]] == [pen["id"]]


@pytest.mark.django_db
def test_wanting_one_too_puts_it_on_the_wishlist_once(ana, budi):
    pen = gear(ana, "Teal pen", visibility="public", tags=["pens"])
    url = f"{FEED}/drawer/{pen['id']}/wish/"
    assert call(budi, "post", url)["wished"] is True
    call(budi, "post", url)
    wishlist = f"{COLLECTION}/items/?wishlist=true"
    [wish] = call(budi, "get", wishlist)["results"]
    assert (wish["name"], wish["status"], wish["visibility"]) == ("Teal pen", "wanted", "private")
    assert (wish["description"], wish["tags"]) == ("Seen in @ana's drawer.", ["pens"])

    call(budi, "delete", url, status=204)
    assert call(budi, "get", f"{FEED}/drawer/{pen['id']}/")["wished"] is False
    assert call(budi, "get", wishlist)["results"] == []
    assert call(budi, "post", url)["wished"] is True
    [again] = call(budi, "get", wishlist)["results"]
    assert again["id"] == wish["id"]

    # Bought since: it stays.
    call(budi, "post", f"{COLLECTION}/items/{wish['id']}/lots/", {}, 201)
    call(budi, "delete", url, status=204)
    assert call(budi, "get", f"{FEED}/drawer/{pen['id']}/")["wished"] is True
    call(ana, "post", url, status=400)

    # The wish outlives the maker's account.
    services.erase_owner_data(User.objects.get(email="ana@example.com"))
    assert Item.objects.get(pk=wish["id"]).wished_from is None


@pytest.mark.django_db
def test_blocked_hidden_and_taken_down_things_are_gone(ana, budi):
    pen, tape = gear(ana, "Pen", visibility="public"), gear(ana, "Tape", visibility="public")
    call(budi, "post", f"{FEED}/drawer/{pen['id']}/report/", {"reason": "spam"}, 204)
    assert Report.objects.get().subject == "Pen"
    assert names(budi) == ["Tape"]
    call(budi, "get", f"{FEED}/drawer/{pen['id']}/", status=404)
    call(ana, "post", f"{FEED}/drawer/{tape['id']}/report/", {"reason": "spam"}, 400)

    call(ana, "post", f"{FEED}/authors/budi/block/", status=204)
    assert names(budi) == []
    call(budi, "get", f"{FEED}/drawer/{tape['id']}/", status=404)

    services.take_down(Item.objects.get(name="Tape"), User.objects.get(email="ana@example.com"))
    assert names(ana) == ["Pen"]


@pytest.mark.django_db
def test_the_feed_tells_it_once_for_everything_of_a_day(ana, budi):
    pens = [gear(ana, name) for name in ("Teal", "Olive", "Berry")]
    arrange(ana, add=[pens[0]["id"], pens[1]["id"]])
    arrange(ana, add=[pens[2]["id"]])
    [shown] = news(budi)
    assert sorted(shown) == ["Berry", "Olive", "Teal"]

    # Away and back again is no news, and what's private now isn't shown.
    arrange(ana, remove=[pens[1]["id"]])
    assert sorted(news(budi)[0]) == ["Berry", "Teal"]
    arrange(ana, add=[pens[1]["id"]])
    assert Activity.objects.filter(type="showed").count() == 1
    assert len(Activity.objects.get(type="showed").payload["items"]) == 3


@pytest.mark.django_db
def test_the_page_on_the_web_is_off_until_its_maker_turns_it_on(ana, budi, settings):
    settings.SITE_URL = "https://snailog.test"
    creation(ana, "Public page")
    creation(ana, "Secret page", visibility="private")
    creation(ana, "Unlisted page", visibility="unlisted")
    creation(ana, "Sensitive page", sensitive=True)
    gear(ana, "Teal pen", visibility="public")
    anyone = APIClient()
    assert anyone.get("/u/journal/ana/").status_code == 404
    assert call(budi, "get", f"{FEED}/authors/ana/")["web_url"] is None

    me = call(ana, "patch", "/api/v1/users/me/profile/", {"web_page": True})
    assert (me["web_page"], me["web_url"]) == (True, "https://snailog.test/journal/@ana")
    assert call(budi, "get", f"{FEED}/authors/ana/")["web_url"] == me["web_url"]
    page = anyone.get("/u/journal/Ana/")
    html = page.content.decode()
    assert "Public page" in html
    assert "Teal pen" in anyone.get("/u/journal/ana/?show=drawer").content.decode()
    for hidden in ("Secret page", "Unlisted page", "Sensitive page", "ana@example.com"):
        assert hidden not in html
    assert page["X-Robots-Tag"] == "noindex"

    # Each hobby has its own page, and its own switch.
    assert anyone.get("/u/bonsai/ana/").status_code == 404
    assert anyone.get("/u/nothing/ana/").status_code == 404
    bonsai = {"HTTP_X_SNAILOG_APP": "bonsai"}
    other = ana.get("/api/v1/users/me/profile/", **bonsai).json()
    assert (other["web_page"], other["web_url"]) == (False, "https://snailog.test/bonsai/@ana")

    call(ana, "patch", "/api/v1/users/me/profile/", {"web_page": False})
    assert anyone.get("/u/journal/ana/").status_code == 404


@pytest.mark.django_db
def test_a_shared_page_lives_on_the_site_and_leads_to_the_app(ana, settings):
    settings.SITE_URL = "https://snailog.test"
    page = creation(ana, "Quiet page", visibility="unlisted", sensitive=True)
    url = f"https://snailog.test/journal/p/{page['id']}"
    mine = call(ana, "get", f"{COLLECTION}/items/{page['id']}/")
    assert mine["share_url"] == url

    def html() -> str:  # as site/worker.js asks for it
        return APIClient().get(f"/s/{page['id']}/").content.decode()

    assert "intent://snailog.test/journal/p/" in html().replace("\\u002D", "-")
    assert "journal/@ana" not in html()  # her own page is off
    call(ana, "patch", "/api/v1/users/me/profile/", {"web_page": True})
    assert 'href="https://snailog.test/journal/@ana"' in html()

    assert "play.google.com" not in html()
    settings.ON_GOOGLE_PLAY = ["journaling"]
    assert 'href="https://play.google.com/store/apps/details?id=com.snailog.journal"' in html()


@pytest.mark.django_db
def test_a_handle_can_have_dots(ana):
    client_for("maya@example.com", "maya.makes", name="Maya")
    author = f"{FEED}/authors/maya.makes/"
    assert call(ana, "get", author)["name"] == "Maya"
    assert call(ana, "post", f"{author}follow/")["is_following"] is True
