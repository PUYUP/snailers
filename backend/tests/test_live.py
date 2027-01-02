"""Live sessions: start a draft creation, follow along, finish to publish."""

import datetime as dt
import io
import uuid

import pytest
from django.core.files.storage import default_storage
from django.core.files.uploadedfile import SimpleUploadedFile
from django.utils import timezone
from PIL import Image
from rest_framework.exceptions import ValidationError
from rest_framework.test import APIClient

from apps.collection.models import Item, ItemPhoto
from apps.feed.models import Report
from apps.live import services
from apps.live.models import LiveSession, LiveUpdate
from tests.device import uploaded
from tests.test_auth_flow import PASSWORD
from tests.test_feed import COLLECTION, FEED, call, client_for, feed_names

LIVE = "/api/v1/live"
ACTIVITY = "/api/v1/activity"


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
    """For everyone, unless `extra` says otherwise."""
    return call(client, "post", f"{LIVE}/", {"name": name, "visibility": "public", **extra}, 201)


def names(client: APIClient, state: str = "now") -> list[str]:
    return [s["name"] for s in call(client, "get", f"{LIVE}/?state={state}")]


@pytest.mark.django_db
def test_reporting_what_is_live_takes_it_off_my_screen(ana, budi):
    session = start(ana)
    call(budi, "post", f"{LIVE}/{session['id']}/report/", {"reason": "harassment"}, 204)
    assert Report.objects.get().item_id == uuid.UUID(session["creation_id"])
    assert names(budi) == []
    call(budi, "get", f"{LIVE}/{session['id']}/", status=404)
    assert names(ana) == ["Tuesday page"]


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
        f"{url}/updates/", {"photo": uploaded(ana, photo()), "note": "base layer"}, format="json"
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
def test_how_it_looks_and_who_sees_it_can_change_while_live(ana, budi):
    session = start(ana, sensitive=True)
    url = f"{LIVE}/{session['id']}/"
    changes = {"name": "Garden page", "sensitive": False, "pack": "botanical"}
    call(ana, "patch", url, {"status": "gluing"})
    changed = call(ana, "patch", url, changes)
    assert {key: changed[key] for key in changes} == changes
    assert changed["status"] == "gluing"  # only what's sent
    assert names(budi) == ["Garden page"]

    assert call(ana, "patch", url, {"visibility": "private"})["visibility"] == "private"
    assert names(budi) == []
    call(budi, "get", url, status=404)
    call(ana, "patch", url, {"visibility": "public"})
    assert names(budi) == ["Garden page"]
    call(ana, "post", f"{url}cancel/")
    call(ana, "patch", url, {"name": "Too late"}, 400)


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

    # The list shows them by their photos: to others only the shared one.
    for item in (washi, secret):
        ItemPhoto.objects.create(item_id=item["id"], image=photo())
    assert len(call(budi, "get", f"{LIVE}/")[0]["material_photos"]) == 1
    assert len(call(ana, "get", f"{LIVE}/")[0]["material_photos"]) == 2


@pytest.mark.django_db
def test_the_list_shows_the_latest_photos_of_a_session(ana, budi):
    session = start(ana)
    assert call(budi, "get", f"{LIVE}/")[0]["photos"] == []
    LiveUpdate.objects.create(session_id=session["id"], note="only words")
    for _ in range(6):
        LiveUpdate.objects.create(session_id=session["id"], image=photo())
    listed = call(budi, "get", f"{LIVE}/")[0]
    assert len(listed["photos"]) == 5
    assert listed["photos"][-1].split("?")[0] == listed["cover"].split("?")[0]


@pytest.mark.django_db
def test_who_sees_which_sessions(ana, budi):
    public = start(ana, "Public page")
    unlisted = start(budi, "Link page", visibility="unlisted")
    carla = client_for("carla@example.com", "carla")
    private = start(carla, "Private page", visibility="private")

    dewi = client_for("dewi@example.com", "dewi")
    assert names(dewi) == ["Public page"]  # only public ones are listed
    assert names(budi) == ["Link page", "Public page"]  # and one's own
    call(ana, "get", f"{LIVE}/{unlisted['id']}/")  # but unlisted opens by link
    call(ana, "get", f"{LIVE}/{private['id']}/", status=404)
    assert call(carla, "get", f"{LIVE}/{private['id']}/")["mine"] is True

    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert names(budi) == ["Link page"]
    call(budi, "get", f"{LIVE}/{public['id']}/", status=404)


@pytest.mark.django_db
def test_finishing_publishes_with_the_last_timeline_photo_as_cover(ana, budi):
    session = start(ana, "Wednesday page", sensitive=True)
    ana.post(
        f"{LIVE}/{session['id']}/updates/",
        {"photo": uploaded(ana, photo()), "note": "done!"},
        format="json",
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
def test_a_session_is_private_until_its_maker_says_otherwise(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    session = call(ana, "post", f"{LIVE}/", {"name": "Tuesday page"}, 201)
    url = f"{LIVE}/{session['id']}/"
    assert session["visibility"] == "private"
    call(budi, "get", url, status=404)
    # Its maker finds it back where everyone's are, and nobody else does.
    assert (names(ana), names(budi)) == (["Tuesday page"], [])
    at_home = [call(one, "get", "/api/v1/home/")["live_now"] for one in (ana, budi)]
    assert [[s["visibility"] for s in now] for now in at_home] == [["private"], []]
    ended = call(ana, "post", f"{url}finish/")
    assert (ended["finished"], ended["visibility"]) == (True, "private")
    assert names(ana, "recent") == []
    assert (names(budi), names(budi, "recent"), feed_names(budi)) == ([], [], [])
    assert call(budi, "get", f"{ACTIVITY}/?author=ana")["results"] == []
    assert call(budi, "get", "/api/v1/notifications/")["results"] == []


@pytest.mark.django_db
def test_who_sees_it_is_chosen_again_when_it_ends(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    quiet = start(ana, "Made alone", visibility="private")
    url = f"{LIVE}/{quiet['id']}/finish/"
    call(ana, "post", url, {"visibility": "everyone"}, 400)
    assert call(ana, "post", url, {"visibility": "public"})["visibility"] == "public"
    assert feed_names(budi) == ["Made alone"]
    # Nobody is asked to come and watch what's over.
    told = [row["type"] for row in call(budi, "get", "/api/v1/notifications/")["results"]]
    assert "following_went_live" not in told

    shown = start(ana, "Watched by all")
    ended = call(ana, "post", f"{LIVE}/{shown['id']}/finish/", {"visibility": "private"})
    assert (ended["finished"], ended["visibility"]) == (True, "private")
    assert feed_names(budi) == ["Made alone"]
    call(budi, "get", f"{LIVE}/{shown['id']}/", status=404)
    call(budi, "get", f"{FEED}/{shown['creation_id']}/", status=404)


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
    ana.post(f"{LIVE}/{session['id']}/updates/", {"photo": uploaded(ana, photo())}, format="json")
    name = LiveUpdate.objects.get().image.name or ""
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not LiveUpdate.objects.exists()
    assert not default_storage.exists(name)


@pytest.mark.django_db
def test_a_session_read_before_it_ended_cannot_end_it_again(ana):
    session = start(ana)
    stale = LiveSession.objects.get(pk=session["id"])  # as a second request would hold it
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    with pytest.raises(ValidationError):
        services.finish(stale, stale.owner)
    with pytest.raises(ValidationError):
        services.cancel(stale)
    with pytest.raises(ValidationError):
        services.add_update(stale, note="too late")
    assert Item.objects.get(pk=session["creation_id"]).photos.count() == 0


@pytest.mark.django_db
def test_photo_files_go_when_the_timeline_entry_is_not_saved(ana, monkeypatch):
    session = LiveSession.objects.get(pk=start(ana)["id"])
    token = uploaded(ana, photo())
    written: list[str] = []
    original = default_storage.save

    def save(name, content, **kwargs):
        written.append(original(name, content, **kwargs))
        return written[-1]

    def fail(*args, **kwargs):
        raise RuntimeError("database went away")

    monkeypatch.setattr(default_storage, "save", save)
    monkeypatch.setattr(LiveUpdate, "save", fail)
    with pytest.raises(RuntimeError):
        services.add_update(session, photo=token)
    assert len(written) == 2
    assert not any(default_storage.exists(name) for name in written)


@pytest.mark.django_db
def test_every_live_photo_ends_up_on_the_creation(ana, budi, django_capture_on_commit_callbacks):
    session = start(ana, "Thursday page")
    updates = f"{LIVE}/{session['id']}/updates/"
    for note in [f"step {n}" for n in range(1, 10)] + ["done!"]:
        ana.post(updates, {"photo": uploaded(ana, photo()), "note": note}, format="json")
    call(ana, "post", updates, {"note": "only words"}, 201)
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")

    # The result first, then the steps in order.
    url = f"{COLLECTION}/items/{session['creation_id']}/"
    photos = call(ana, "get", url)["photos"]
    assert [p["caption"] for p in photos] == ["done!"] + [f"step {n}" for n in range(1, 10)]
    assert call(budi, "get", f"{FEED}/")["results"][0]["photo_count"] == 10
    shown = call(budi, "get", f"{FEED}/{session['creation_id']}/")["photos"]
    assert [p["caption"] for p in shown] == [p["caption"] for p in photos]

    # One removed from the creation is gone from the timeline too; its words stay.
    name = ItemPhoto.objects.get(pk=photos[0]["id"]).image.name or ""
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "delete", f"{COLLECTION}/photos/{photos[0]['id']}/", status=204)
    assert not default_storage.exists(name)
    timeline = call(budi, "get", f"{LIVE}/{session['id']}/")["timeline"]
    assert sum(1 for entry in timeline if entry["image"]) == 9
    assert [e["note"] for e in timeline if not e["image"]] == ["done!", "only words"]
    for update in LiveUpdate.objects.exclude(image=""):
        assert default_storage.exists(update.image.name or "")


@pytest.mark.django_db
def test_live_photos_come_after_the_creations_own(ana):
    session = start(ana)
    own = f"{COLLECTION}/items/{session['creation_id']}/photos/"
    assert (
        ana.post(
            own, {"photo": uploaded(ana, photo()), "caption": "mine"}, format="json"
        ).status_code
        == 201
    )
    ana.post(f"{LIVE}/{session['id']}/updates/", {"photo": uploaded(ana, photo())}, format="json")
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    photos = call(ana, "get", f"{COLLECTION}/items/{session['creation_id']}/")["photos"]
    assert [p["caption"] for p in photos] == ["mine", ""]

    # The session shows both, each once, and a caption changed later.
    call(ana, "patch", f"{COLLECTION}/photos/{photos[1]['id']}/", {"caption": "glued"})
    timeline = call(ana, "get", f"{LIVE}/{session['id']}/")["timeline"]
    assert sorted(entry["note"] for entry in timeline) == ["glued", "mine"]


@pytest.mark.django_db
def test_a_creation_page_leads_to_its_session_and_opens_for_its_maker(ana, budi):
    session = start(ana, visibility="private")
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    url = f"{FEED}/{session['creation_id']}/"
    page = call(ana, "get", url)
    assert (page["live_session_id"], page["mine"], page["share_url"]) == (session["id"], True, None)
    call(budi, "get", url, status=404)

    glue = call(ana, "post", f"{COLLECTION}/items/", {"kind": "durable", "name": "Glue"}, 201)
    call(
        ana,
        "post",
        f"{COLLECTION}/usages/",
        {"creation": session["creation_id"], "material": glue["id"]},
        201,
    )
    page = call(ana, "get", url)  # my own private material has a name for me
    assert ([m["name"] for m in page["materials"]], page["hidden_materials"]) == (["Glue"], 0)
    call(ana, "patch", f"{COLLECTION}/items/{session['creation_id']}/", {"visibility": "public"})
    page = call(budi, "get", url)
    assert (page["mine"], page["materials"], page["hidden_materials"]) == (False, [], 1)


@pytest.mark.django_db
def test_a_creation_knows_the_session_it_was_made_in(ana):
    session = start(ana, visibility="private")
    url = f"{COLLECTION}/items/{session['creation_id']}/"
    assert call(ana, "get", url)["live_session_id"] == session["id"]
    call(ana, "post", f"{LIVE}/{session['id']}/updates/", {"note": "base layer"}, 201)
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    made = call(ana, "get", url)["live_session_id"]
    assert [e["note"] for e in call(ana, "get", f"{LIVE}/{made}/")["timeline"]] == ["base layer"]

    page = call(ana, "post", f"{COLLECTION}/items/", {"kind": "creation", "name": "Quiet"}, 201)
    assert page["live_session_id"] is None
    listed = call(ana, "get", f"{COLLECTION}/items/?kind=creation")["results"]
    assert {i["name"]: i["live_session_id"] for i in listed} == {
        "Tuesday page": session["id"],
        "Quiet": None,
    }


@pytest.mark.django_db
def test_a_moment_sent_later_keeps_its_time_and_is_never_doubled(ana, budi):
    session = start(ana)
    url = f"{LIVE}/{session['id']}/updates/"
    started = LiveSession.objects.get()
    LiveSession.objects.update(started_at=started.started_at - dt.timedelta(hours=1))
    started.refresh_from_db()
    taken = started.started_at + dt.timedelta(minutes=10)
    late = {"note": "offline", "client_id": str(uuid.uuid4()), "taken_at": taken.isoformat()}
    call(ana, "post", url, {"note": "now"}, 201)
    call(ana, "post", url, late, 201)
    again = call(ana, "post", url, late, 201)  # the answer got lost on the way
    assert [entry["note"] for entry in again["timeline"]] == ["offline", "now"]
    assert LiveUpdate.objects.get(note="offline").created_at == taken

    # Never before it began or after now, whatever the phone's clock says.
    for at in (started.started_at - dt.timedelta(days=1), timezone.now() + dt.timedelta(days=1)):
        call(ana, "post", url, {"note": "clock", "taken_at": at.isoformat()}, 201)
    for update in LiveUpdate.objects.filter(note="clock"):
        assert started.started_at <= update.created_at <= timezone.now()

    other = start(budi, "Mine")
    call(budi, "post", f"{LIVE}/{other['id']}/updates/", late, 400)


@pytest.mark.django_db
def test_a_video_is_a_moment_that_grows(ana, budi, django_capture_on_commit_callbacks):
    session = start(ana)
    LiveSession.objects.update(started_at=timezone.now() - dt.timedelta(hours=3))
    url = f"{LIVE}/{session['id']}"
    began = timezone.now() - dt.timedelta(minutes=100)
    film = {
        "client_id": str(uuid.uuid4()),
        "taken_at": began.isoformat(),
        "video_ms": 0,
        "video_heard": True,
        "video_going": True,
    }
    call(ana, "post", f"{url}/updates/", film, 201)  # it began: there's no still yet
    (seen,) = call(budi, "get", f"{url}/")["timeline"]
    assert (seen["kind"], seen["image"]) == ("update", None)
    assert (seen["video_ms"], seen["video_heard"], seen["video_going"]) == (0, True, True)

    names = []
    for minutes, going in ((5, True), (90, False)):
        film |= {"video_ms": minutes * 60_000, "video_going": going}
        film["photo"] = uploaded(ana, photo())
        with django_capture_on_commit_callbacks(execute=True):
            call(ana, "post", f"{url}/updates/", film, 201)
            call(ana, "post", f"{url}/updates/", film, 201)  # the answer didn't arrive
        names.append(LiveUpdate.objects.get().image.name)
    assert [default_storage.exists(name) for name in names] == [False, True]
    call(ana, "post", f"{url}/updates/", {"note": "dry"}, 201)
    video, note = call(budi, "get", f"{url}/")["timeline"]
    assert (video["video_ms"], video["note"]) == (None, "")  # a photo, for others
    assert video["image"]
    video, note = call(ana, "get", f"{url}/")["timeline"]
    assert (video["video_ms"], video["video_going"]) == (90 * 60_000, False)
    assert video["image"]
    assert note["video_ms"] is None
    assert dt.datetime.fromisoformat(video["at"]) == began

    # Only a video can become a longer one.
    plain = {"note": "words", "client_id": str(uuid.uuid4())}
    call(ana, "post", f"{url}/updates/", plain, 201)
    call(ana, "post", f"{url}/updates/", {**plain, "video_ms": 5}, 400)

    call(ana, "post", f"{url}/finish/")
    ended = LiveSession.objects.get()
    # Half an hour of nothing before it, and then all of the video.
    assert ended.minutes == pytest.approx(30 + 100, abs=1)
    assert ItemPhoto.objects.get().image.name == names[1]
    # Without its still it was a video all the same.
    ItemPhoto.objects.get().delete()
    assert LiveUpdate.objects.filter(video_ms__gt=0, image="").count() == 1
    assert [len(call(who, "get", f"{url}/")["timeline"]) for who in (ana, budi)] == [3, 2]


@pytest.mark.django_db
def test_where_a_video_was_paused_is_known_to_its_maker(ana, budi):
    session = start(ana)
    LiveSession.objects.update(started_at=timezone.now() - dt.timedelta(hours=5))
    url = f"{LIVE}/{session['id']}"
    hour = 3_600_000
    film = {
        "client_id": str(uuid.uuid4()),
        "taken_at": (timezone.now() - dt.timedelta(hours=5)).isoformat(),
        "video_ms": hour,
        "video_going": True,
        "video_parts": [0, hour],
    }
    call(ana, "post", f"{url}/updates/", film, 201)
    film |= {"video_ms": 2 * hour, "video_parts": [0, hour, 4 * hour, hour]}
    call(ana, "post", f"{url}/updates/", film, 201)
    (mine,), (theirs,) = (call(who, "get", f"{url}/")["timeline"] for who in (ana, budi))
    assert (mine["video_parts"], theirs["video_parts"]) == (film["video_parts"], [])
    for wrong in ([0], [0, -1], [0, "long"]):
        call(ana, "post", f"{url}/updates/", {**film, "video_parts": wrong}, 400)
    call(ana, "post", f"{url}/finish/")
    # Two hours at it, and no more of the pause than of any other.
    assert 120 <= LiveSession.objects.get().minutes < 200


@pytest.mark.django_db
def test_a_video_nobody_ended_is_over_with_its_session(ana):
    session = start(ana)
    url = f"{LIVE}/{session['id']}"
    film = {"video_ms": 0, "video_going": True}
    call(ana, "post", f"{url}/updates/", film, 201)
    call(ana, "post", f"{url}/updates/", {"video_ms": -1}, 400)
    call(ana, "post", f"{url}/finish/")
    assert not LiveUpdate.objects.get().video_going


@pytest.mark.django_db
def test_another_picture_of_a_video_becomes_the_cover(
    ana, budi, django_capture_on_commit_callbacks
):
    session = start(ana)
    url = f"{LIVE}/{session['id']}"
    film = {"client_id": str(uuid.uuid4()), "video_ms": 60_000}
    call(ana, "post", f"{url}/updates/", {**film, "photo": uploaded(ana, photo())}, 201)
    note = {"note": "dry", "client_id": str(uuid.uuid4())}
    call(ana, "post", f"{url}/updates/", {**note, "photo": uploaded(ana, photo())}, 201)

    def choose(client, moment: str, status: int) -> dict:
        chosen = {"moment": moment, "photo": uploaded(client, photo())}
        with django_capture_on_commit_callbacks(execute=True):
            return call(client, "post", f"{url}/cover/", chosen, status)

    choose(ana, film["client_id"], 400)  # not while it goes on
    call(ana, "post", f"{url}/finish/")
    before = LiveUpdate.objects.get(pk=film["client_id"]).image.name
    assert ItemPhoto.objects.first().image.name != before  # the last one is the cover
    choose(budi, film["client_id"], 403)
    choose(ana, note["client_id"], 404)
    seen = choose(ana, film["client_id"], 200)
    after = LiveUpdate.objects.get(pk=film["client_id"]).image.name
    assert [default_storage.exists(name) for name in (before, after)] == [False, True]
    assert seen["timeline"][0]["image"]
    photos = list(ItemPhoto.objects.all())
    assert len(photos) == 2  # in the place of what it was shown by
    assert (photos[0].image.name, [one.position for one in photos]) == (after, [0, 1])

    # Taken off the creation it can still be its cover again.
    photos[0].delete()
    choose(ana, film["client_id"], 200)
    assert (
        ItemPhoto.objects.first().image.name == LiveUpdate.objects.get(video_ms=60_000).image.name
    )
    assert ItemPhoto.objects.count() == 2


@pytest.mark.django_db
def test_what_was_called_off_is_only_its_makers(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    session = start(ana)
    url, page = f"{LIVE}/{session['id']}/", f"{FEED}/{session['creation_id']}/"
    told = "/api/v1/notifications/"

    def heard() -> tuple[list[str], int]:
        rows = call(budi, "get", told)["results"]
        unread = call(budi, "get", f"{told}unread-count/")["count"]
        return [row["item_name"] for row in rows], unread

    call(budi, "get", url)
    assert heard() == (["Tuesday page"], 1)
    call(ana, "post", f"{url}cancel/")
    # From that moment on, also for who was watching, and for who was told of it.
    for state in ("now", "recent"):
        assert names(budi, state) == []
    call(budi, "get", url, status=404)
    call(budi, "get", page, status=404)
    call(budi, "post", f"{url}stickers/", {"sticker": "so_neat"}, 404)
    assert call(budi, "get", f"{ACTIVITY}/?author=ana")["results"] == []
    assert heard() == ([], 0)
    assert call(ana, "get", url)["finished"] is False
    Item.objects.filter(pk=session["creation_id"]).update(published_at=timezone.now())
    call(budi, "get", url)
    assert heard() == (["Tuesday page"], 1)


@pytest.mark.django_db
def test_it_is_put_together_once_for_all_who_watch(
    ana, budi, django_assert_max_num_queries, django_capture_on_commit_callbacks
):
    session = start(ana)
    url = f"{LIVE}/{session['id']}/"

    def note(words: str) -> None:
        with django_capture_on_commit_callbacks(execute=True):
            call(ana, "post", f"{url}updates/", {"note": words}, 201)

    for n in range(5):
        note(f"Note {n}")
    first = call(budi, "get", url)
    cici = client_for("cici@example.com", "cici")
    call(cici, "post", f"{FEED}/authors/ana/follow/")
    with django_assert_max_num_queries(3):
        again = call(cici, "get", url)
    assert again == {**first, "is_following": True}
    assert not first["mine"]
    # Each new thing is there at once; what the maker sees is never shared.
    note("Now the corner")
    assert [one["note"] for one in call(cici, "get", url)["timeline"]][-1] == "Now the corner"
    assert call(ana, "get", url)["mine"]
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "patch", url, {"visibility": "private"})
    call(cici, "get", url, status=404)
