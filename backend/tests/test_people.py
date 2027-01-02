"""Who something is for: nobody else, chosen people, followers, whoever has the link, everyone;
asking to come in, groups, and finding people."""

import itertools
import uuid

import pytest
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.notifications.models import Notification
from apps.people.models import Circle, Guest
from tests.device import uploaded
from tests.test_feed import COLLECTION, FEED, call, client_for
from tests.test_live import ACTIVITY, LIVE, photo

PEOPLE = "/api/v1/people"
SECRET = "Letter to my sister"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    """Chosen by Ana wherever somebody is."""
    return client_for("budi@example.com", "budi", name="Budi")


@pytest.fixture
def cici(db) -> APIClient:
    """Follows Ana."""
    return client_for("cici@example.com", "cici", name="Cici")


@pytest.fixture
def dewi(db) -> APIClient:
    """A stranger."""
    return client_for("dewi@example.com", "dewi", name="Dewi")


def follow(client: APIClient, handle: str) -> None:
    call(client, "post", f"{FEED}/authors/{handle}/follow/")


def start(client: APIClient, visibility: str, **extra) -> dict:
    body = {"name": SECRET, "visibility": visibility, "tags": ["letters"], **extra}
    return call(client, "post", f"{LIVE}/", body, 201)


def inbox(client: APIClient) -> list[str]:
    found = call(client, "get", "/api/v1/notifications/")
    return [one["type"] for one in found["results"]]


def guests(client: APIClient, item: str) -> dict:
    return call(client, "get", f"{PEOPLE}/guests/{item}/")


def sees(viewer: APIClient, creation: str, session: str) -> dict[str, bool]:
    """Everywhere somebody could come across it: whether it's there."""

    def there(path: str) -> bool:
        response = viewer.get(path)
        return response.status_code == 200 and SECRET in response.content.decode()

    return {
        "live": there(f"{LIVE}/{session}/"),
        "live now": there(f"{LIVE}/"),
        "live recently": there(f"{LIVE}/?state=recent"),
        "home": there("/api/v1/home/"),
        "card": there(f"{FEED}/{creation}/"),
        "feed": there(f"{FEED}/"),
        "maker": there(f"{FEED}/?author=ana"),
        "following": there(f"{FEED}/?following=true"),
        "hashtag": there(f"{FEED}/?tag=letters"),
        "activity": there(f"{ACTIVITY}/"),
        "notifications": there("/api/v1/notifications/"),
        "comments": viewer.get(f"/api/v1/feed/{creation}/comments/").status_code == 200,
        "reacting": viewer.post(f"{FEED}/{creation}/like/").status_code == 200,
        "shared": there(f"/api/v1/public/items/{creation}/"),
        "web": there(f"/s/{creation}/"),
    }


NOWHERE: dict[str, bool] = {}
BY_LINK = {"live", "card", "comments", "reacting"}


@pytest.mark.django_db
@pytest.mark.parametrize("live", [True, False])
@pytest.mark.parametrize(
    ("visibility", "who"),
    [
        ("private", set()),
        ("selected", {"budi"}),
        ("followers", {"cici"}),
        ("unlisted", {"budi", "cici", "dewi"}),
        ("public", {"budi", "cici", "dewi"}),
    ],
)
def test_only_whom_it_is_for_comes_across_it(ana, budi, cici, dewi, visibility, who, live):
    follow(cici, "ana")
    session = start(ana, visibility, guests=["budi"])
    creation = session["creation_id"]
    moment = {"photo": uploaded(ana, photo()), "note": "first"}
    call(ana, "post", f"{LIVE}/{session['id']}/updates/", moment, 201)
    if not live:
        call(ana, "post", f"{LIVE}/{session['id']}/finish/", {})
    for name, viewer in {"budi": budi, "cici": cici, "dewi": dewi}.items():
        found = {where for where, there in sees(viewer, creation, session["id"]).items() if there}
        if name not in who:
            assert found == set(), (visibility, name)
            assert viewer.get(f"{LIVE}/{session['id']}/").status_code == 404
            continue
        by_link = {"live"} if live else BY_LINK
        assert by_link <= found, (visibility, name)
        if visibility in ("selected", "followers"):
            # In the app only, and never where a stranger looks.
            assert not {"shared", "web", "feed", "hashtag"} & found
            assert ("live now" if live else "maker") in found
            assert {"activity", "notifications"} <= found
    own = {where for where, there in sees(ana, creation, session["id"]).items() if there}
    assert ("live now" if live else "card") in own


@pytest.mark.django_db
def test_a_block_is_stronger_than_being_chosen(ana, budi):
    session = start(ana, "selected", guests=["budi"])
    call(budi, "get", f"{LIVE}/{session['id']}/")
    call(ana, "post", f"{FEED}/authors/budi/block/", status=204)
    call(budi, "get", f"{LIVE}/{session['id']}/", status=404)
    call(budi, "get", f"{PEOPLE}/door/{session['id']}/", status=404)
    call(ana, "delete", f"{FEED}/authors/budi/block/", status=204)
    # Not a guest again by that alone.
    assert call(budi, "get", f"{PEOPLE}/door/{session['id']}/")["state"] == "shut"


@pytest.mark.django_db
def test_asking_to_come_in(ana, budi, dewi):
    session = start(ana, "selected")
    item = session["creation_id"]
    for pk in (item, session["id"]):  # a link to either
        door = call(budi, "get", f"{PEOPLE}/door/{pk}/")
        assert door["state"] == "shut"
        assert door["author"]["handle"] == "ana"
        assert SECRET not in str(door)
    assert call(budi, "post", f"{PEOPLE}/door/{item}/")["state"] == "asking"
    call(budi, "post", f"{PEOPLE}/door/{item}/")  # twice is once
    call(dewi, "post", f"{PEOPLE}/door/{item}/")
    assert inbox(ana) == ["asked_in", "asked_in"]
    assert call(ana, "get", f"{LIVE}/{session['id']}/")["asking"] == 2
    call(budi, "get", f"{LIVE}/{session['id']}/", status=404)  # not yet

    assert [one["handle"] for one in guests(ana, item)["asking"]] == ["budi", "dewi"]
    now = call(ana, "patch", f"{PEOPLE}/guests/{item}/", {"add": ["budi"], "take_off": ["dewi"]})
    assert [one["handle"] for one in now["let_in"]] == ["budi"]
    assert now["asking"] == []
    assert inbox(budi) == ["invited_live"]
    assert call(budi, "get", f"{PEOPLE}/door/{item}/")["state"] == "open"
    assert call(budi, "get", f"{LIVE}/{session['id']}/")["asking"] == 0
    # Not let in: no asking on and on, and nobody tells them either.
    assert call(dewi, "post", f"{PEOPLE}/door/{item}/")["state"] == "refused"
    assert inbox(dewi) == []
    call(dewi, "get", f"{LIVE}/{session['id']}/", status=404)


@pytest.mark.django_db
def test_asking_can_be_taken_back(ana, budi):
    item = start(ana, "selected")["creation_id"]
    call(budi, "post", f"{PEOPLE}/door/{item}/")
    call(budi, "delete", f"{PEOPLE}/door/{item}/", status=204)
    assert guests(ana, item)["asking"] == []
    assert inbox(ana) == []
    assert call(budi, "get", f"{PEOPLE}/door/{item}/")["state"] == "shut"


@pytest.mark.django_db
def test_there_is_no_door_to_what_is_private_or_a_draft(ana, budi):
    session = start(ana, "private")
    for pk in (session["id"], session["creation_id"], uuid.uuid4()):
        call(budi, "get", f"{PEOPLE}/door/{pk}/", status=404)
        call(budi, "post", f"{PEOPLE}/door/{pk}/", status=404)
    call(ana, "patch", f"{LIVE}/{session['id']}/", {"visibility": "selected"})
    call(budi, "get", f"{PEOPLE}/door/{session['id']}/")
    call(ana, "post", f"{LIVE}/{session['id']}/cancel/", {})
    call(budi, "get", f"{PEOPLE}/door/{session['id']}/", status=404)


@pytest.mark.django_db
def test_without_a_username_nobody_can_ask(ana, db):
    nameless = client_for("who@example.com", None)
    item = start(ana, "selected")["creation_id"]
    call(nameless, "post", f"{PEOPLE}/door/{item}/", status=400)
    assert not Guest.objects.exists()


@pytest.mark.django_db
def test_followers_see_who_to_follow_at_the_door(ana, dewi):
    session = start(ana, "followers")
    door = call(dewi, "post", f"{PEOPLE}/door/{session['id']}/")
    assert (door["state"], door["visibility"]) == ("shut", "followers")
    assert not Guest.objects.exists()
    follow(dewi, "ana")
    assert call(dewi, "get", f"{PEOPLE}/door/{session['id']}/")["state"] == "open"
    call(dewi, "get", f"{LIVE}/{session['id']}/")


@pytest.mark.django_db
def test_who_is_taken_off_loses_it_and_hears_nothing(ana, budi):
    session = start(ana, "selected", guests=["budi"])
    item = session["creation_id"]
    assert inbox(budi) == ["invited_live"]
    call(ana, "patch", f"{PEOPLE}/guests/{item}/", {"take_off": ["budi"]})
    call(budi, "get", f"{LIVE}/{session['id']}/", status=404)
    assert inbox(budi) == []
    assert call(budi, "get", f"{PEOPLE}/door/{item}/")["state"] == "refused"
    # Chosen again all the same.
    call(ana, "patch", f"{PEOPLE}/guests/{item}/", {"add": ["@Budi"]})
    call(budi, "get", f"{LIVE}/{session['id']}/")


@pytest.mark.django_db
def test_each_hears_it_once_however_often_it_changes(ana, budi, cici):
    follow(cici, "ana")
    session = start(ana, "private")
    item = session["creation_id"]
    call(ana, "patch", f"{PEOPLE}/guests/{item}/", {"add": ["budi"]})
    assert inbox(budi) == []  # it's still nobody else's
    for visibility in ("selected", "private", "selected", "followers", "public"):
        call(ana, "patch", f"{LIVE}/{session['id']}/", {"visibility": visibility})
    assert inbox(budi) == ["invited_live"]
    assert inbox(cici) == ["following_went_live"]
    call(ana, "post", f"{LIVE}/{session['id']}/finish/", {"visibility": "selected"})
    assert inbox(budi) == ["invited", "invited_live"]
    assert inbox(cici) == []  # not for them any more, so not told of either


@pytest.mark.django_db
def test_a_finished_page_for_chosen_people(ana, budi, dewi):
    body = {"kind": "creation", "name": SECRET, "visibility": "selected"}
    item = call(ana, "post", f"{COLLECTION}/items/", body, 201)
    assert item["share_url"]
    call(ana, "patch", f"{PEOPLE}/guests/{item['id']}/", {"add": ["budi", "nobody_here"]})
    assert inbox(budi) == ["invited"]
    assert call(budi, "get", f"{FEED}/{item['id']}/")["visibility"] == "selected"
    call(dewi, "get", f"{FEED}/{item['id']}/", status=404)
    page = APIClient().get(f"/s/{item['id']}/")
    assert page.status_code == 200
    assert SECRET not in page.content.decode()
    assert "Ana" in page.content.decode()
    assert page["X-Robots-Tag"] == "noindex"


@pytest.mark.django_db
def test_somebody_elses_guests_are_nobodys_business(ana, budi):
    item = start(ana, "selected", guests=["budi"])["creation_id"]
    call(budi, "get", f"{PEOPLE}/guests/{item}/", status=404)
    call(budi, "patch", f"{PEOPLE}/guests/{item}/", {"add": ["budi"]}, 404)


@pytest.mark.django_db
def test_materials_are_private_or_shared_as_before(ana):
    for visibility in ("selected", "followers"):
        body = {"kind": "durable", "name": "Pen", "visibility": visibility}
        call(ana, "post", f"{COLLECTION}/items/", body, 400)
    pen = call(ana, "post", f"{COLLECTION}/items/", {"kind": "durable", "name": "Pen"}, 201)
    call(ana, "patch", f"{COLLECTION}/items/{pen['id']}/", {"visibility": "followers"}, 400)


@pytest.mark.django_db
def test_mentions_in_what_is_for_a_few_stay_among_them(ana, budi, dewi):
    body = {"kind": "creation", "name": SECRET, "visibility": "selected"}
    item = call(ana, "post", f"{COLLECTION}/items/", body, 201)["id"]
    call(ana, "patch", f"{PEOPLE}/guests/{item}/", {"add": ["budi"]})
    words = {"text": "@budi and @dewi, look"}
    call(ana, "post", f"/api/v1/feed/{item}/comments/", words, 201)
    assert "mentioned" in inbox(budi)
    assert inbox(dewi) == []
    found = call(ana, "get", f"/api/v1/feed/{item}/comments/people/?q=dewi")
    assert found == []


# ------------------------------------------------------------------------ finding ----


def found(client: APIClient, words: str) -> list[str]:
    return [one["handle"] for one in call(client, "get", f"{PEOPLE}/", {"q": words})]


@pytest.mark.django_db
def test_finding_people(ana, budi, cici, dewi):
    # Budi showed something to everyone; Cici and Dewi never did.
    body = {"kind": "creation", "name": "Sea", "visibility": "public"}
    call(budi, "post", f"{COLLECTION}/items/", body, 201)
    assert found(ana, "bud") == ["budi"]
    assert found(ana, "@BUDI") == ["budi"]
    assert found(ana, "dew") == []
    assert found(ana, "dewi") == ["dewi"]
    assert found(ana, "cic") == []
    follow(cici, "ana")
    assert found(ana, "cic") == ["cici"]  # knows her
    assert found(ana, "ana") == []  # not myself
    assert found(ana, "example.com") == []  # never by email
    assert found(ana, "") == ["cici"]
    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert found(ana, "budi") == []
    assert found(budi, "ana") == []


@pytest.mark.django_db
def test_hundreds_of_people_come_in_pages(ana):
    for number in range(130):
        one = client_for(f"m{number}@example.com", f"maker_{number:03}", name=f"Maker {number:03}")
        follow(one, "ana")
    first = call(ana, "get", f"{PEOPLE}/", {"limit": 50})
    then = call(ana, "get", f"{PEOPLE}/", {"limit": 100, "offset": 50})
    assert (len(first), len(then)) == (50, 80)
    assert len({one["handle"] for one in itertools.chain(first, then)}) == 130


# ------------------------------------------------------------------------- groups ----


@pytest.mark.django_db
def test_groups_to_choose_from(ana, budi, cici, dewi):
    call(ana, "post", f"{PEOPLE}/circles/", {"add": ["budi"]}, 400)  # without a name
    club = call(
        ana, "post", f"{PEOPLE}/circles/", {"name": "Saturday club", "add": ["budi", "cici"]}, 201
    )
    assert club["count"] == 2
    again = {"id": club["id"], "name": "Saturday club", "add": ["budi"]}
    for client in (ana, budi):  # told twice, or somebody else's
        call(client, "post", f"{PEOPLE}/circles/", again, 409)
    assert call(ana, "get", f"{PEOPLE}/circles/{club['id']}/")["count"] == 2
    here = f"{PEOPLE}/circles/{club['id']}/"
    now = call(ana, "patch", here, {"add": ["dewi", "budi"], "take_off": ["cici"]})
    assert [one["handle"] for one in now["people"]] == ["budi", "dewi"]
    call(ana, "post", f"{PEOPLE}/circles/", {"name": "Empty yet"}, 201)
    empty, saturday = call(ana, "get", f"{PEOPLE}/circles/")
    assert (empty["name"], empty["count"], empty["people"]) == ("Empty yet", 0, [])
    assert (saturday["name"], saturday["count"]) == ("Saturday club", 2)
    assert [one["handle"] for one in saturday["people"]] == ["budi", "dewi"]
    call(ana, "delete", f"{PEOPLE}/circles/{empty['id']}/", status=204)
    for path in (here, f"{PEOPLE}/circles/"):
        assert "Saturday" not in budi.get(path).content.decode()
    call(budi, "delete", here, status=404)
    call(ana, "delete", here, status=204)
    assert not Circle.objects.exists()


@pytest.mark.django_db
def test_many_groups_cost_no_more_than_one(ana, django_assert_max_num_queries):
    names = [f"maker{n}" for n in range(12)]
    for name in names:
        client_for(f"{name}@example.com", name, name=name.title())
    for n in range(8):
        call(ana, "post", f"{PEOPLE}/circles/", {"name": f"Group {n}", "add": names}, 201)
    with django_assert_max_num_queries(5):
        groups = call(ana, "get", f"{PEOPLE}/circles/")
    assert [(one["count"], len(one["people"])) for one in groups] == [(12, 5)] * 8


@pytest.mark.django_db
def test_blocking_takes_people_out_of_groups(ana, budi):
    call(ana, "post", f"{PEOPLE}/circles/", {"name": "Club", "add": ["budi"]}, 201)
    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert call(ana, "get", f"{PEOPLE}/circles/")[0]["count"] == 0


@pytest.mark.django_db
def test_old_apps_still_get_an_inbox_they_can_read(ana, budi):
    start(ana, "selected", guests=["budi"])
    [notice] = call(budi, "get", "/api/v1/notifications/")["results"]
    assert notice["type"] == Notification.Type.INVITED_LIVE
    assert Item.objects.get().visibility == "selected"


@pytest.mark.django_db
def test_hundreds_who_ask_are_let_in_at_once(ana, budi, monkeypatch):
    monkeypatch.setattr("apps.people.api.v1.views.PAGE", 50)
    session = start(ana, "selected")
    item = session["creation_id"]
    asking = [
        client_for(f"{name}@example.com", name, name=name.title()).user  # type: ignore[attr-defined]
        for name in (f"maker{n}" for n in range(60))
    ]
    Guest.objects.bulk_create(Guest(item_id=item, person=one, state="asked") for one in asking)
    seen = guests(ana, item)
    assert (len(seen["asking"]), seen["asking_count"], seen["let_in_count"]) == (50, 60, 0)
    now = call(ana, "patch", f"{PEOPLE}/guests/{item}/", {"add_all": True})
    assert (now["asking_count"], len(now["let_in"]), now["let_in_count"]) == (0, 50, 60)
    rest = call(ana, "get", f"{PEOPLE}/guests/{item}/?offset=50")
    assert len(rest["let_in"]) == 10
    found = call(ana, "get", f"{PEOPLE}/guests/{item}/?q=maker59")
    assert [one["handle"] for one in found["let_in"]] == ["maker59"]
    assert found["let_in_count"] == 60


@pytest.mark.django_db
def test_something_new_for_chosen_people(ana, budi, cici):
    follow(cici, "ana")
    page = {"kind": "creation", "name": SECRET, "visibility": "selected", "guests": ["budi"]}
    item = call(ana, "post", f"{COLLECTION}/items/", page, 201)["id"]
    assert inbox(budi) == ["invited"]
    assert inbox(cici) == []
    call(budi, "get", f"{FEED}/{item}/")
    call(cici, "get", f"{FEED}/{item}/", status=404)
    # Materials aren't for anybody in particular.
    washi = {"kind": "consumable", "name": "Washi", "guests": ["budi"]}
    call(ana, "post", f"{COLLECTION}/items/", washi, 400)
