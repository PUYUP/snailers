"""Live for people who follow nobody yet: on home, on the phone, whom to follow, and when."""

import datetime as dt
from unittest import mock

import pytest
from django.core.cache import cache
from django.utils import timezone
from rest_framework.test import APIClient

from apps.feed import services as feed
from apps.feed.models import Hide
from apps.live import plans
from apps.live.models import LiveSession, PlannedLive
from apps.notifications import discovery, services, tasks
from apps.notifications.models import Device, Notification
from tests.device import uploaded
from tests.test_auth_flow import PASSWORD
from tests.test_feed import FEED, call, client_for, creation, png
from tests.test_home import HOME, take_photo
from tests.test_live import LIVE, start
from tests.test_notifications import NOTIFICATIONS, inbox

NOON = dt.datetime(2026, 12, 26, 12, 0, tzinfo=dt.UTC)
SETTINGS = f"{NOTIFICATIONS}/settings/"
PLANNED = f"{LIVE}/planned/"


@pytest.fixture
def ana(db) -> APIClient:
    """A maker who has shown something before."""
    client = client_for("ana@example.com", "ana", name="Ana")
    creation(client, "First page")
    return client


@pytest.fixture
def budi(db) -> APIClient:
    client = client_for("budi@example.com", "budi", name="Budi")
    phone(client)
    return client


def phone(client: APIClient, offset: int = 0, token: str = "") -> None:
    body = {"token": token or client.user.email, "platform": "android", "utc_offset": offset}  # type: ignore[attr-defined]
    call(client, "post", f"{NOTIFICATIONS}/devices/", body, 204)


def shoot(client: APIClient, session: dict, times: int = 3) -> LiveSession:
    for _ in range(times):
        call(
            client,
            "post",
            f"{LIVE}/{session['id']}/updates/",
            {"photo": uploaded(client, png())},
            201,
        )
    return LiveSession.objects.get(pk=session["id"])


def soon(hours: float = 24) -> str:
    return (timezone.now() + dt.timedelta(hours=hours)).isoformat()


# ------------------------------------------------------------------------- on home ----


@pytest.mark.django_db
def test_home_shows_who_is_live_mine_first_and_no_sensitive_one(ana, budi):
    citra = client_for("citra@example.com", "citra", name="Citra")
    shoot(ana, start(ana, "With photos"), 1)
    start(budi, "Mine")
    start(citra, "Blurred", sensitive=True)
    home = call(budi, "get", HOME)
    assert [live["name"] for live in home["live_now"]] == ["Mine", "With photos"]
    assert home["replay"] == []
    assert home["live"] == 3


@pytest.mark.django_db
def test_with_nobody_live_home_shows_what_was_just_missed(ana, budi):
    assert call(budi, "get", HOME)["replay"] == []
    session = start(ana, "Garden letters")
    shoot(ana, session, 3)
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    cache.clear()  # which ones are good is worked out once in a while
    [replay] = call(budi, "get", HOME)["replay"]
    assert (replay["name"], replay["author"]["handle"]) == ("Garden letters", "ana")
    assert len(replay["photos"]) == 3
    assert call(ana, "get", HOME)["replay"] == []  # she was there

    def ended(hours: float) -> None:
        at = timezone.now() - dt.timedelta(hours=hours)
        LiveSession.objects.filter(pk=session["id"]).update(ended_at=at)

    ended(3.9)
    assert len(call(budi, "get", HOME)["replay"]) == 1
    ended(4.1)  # also when it's among the good ones that were looked up before
    assert call(budi, "get", HOME)["replay"] == []
    ended(1)
    call(budi, "post", f"{FEED}/{session['creation_id']}/hide/", status=204)
    assert call(budi, "get", HOME)["replay"] == []


@pytest.mark.django_db
def test_what_was_missed_needs_photos_and_is_never_ones_own(ana, budi):
    for client, name, shots in ((ana, "Two only", 2), (budi, "Mine", 3)):
        session = start(client, name)
        shoot(client, session, shots)
        call(client, "post", f"{LIVE}/{session['id']}/finish/")
    assert call(budi, "get", HOME)["replay"] == []
    assert [one["name"] for one in call(ana, "get", HOME)["replay"]] == ["Mine"]


# --------------------------------------------------------------- someone new is live ----


def offer(session: LiveSession, now: dt.datetime = NOON) -> int:
    LiveSession.objects.filter(pk=session.pk).update(offered_at=None)
    return discovery.offer(str(session.pk), now)


@pytest.mark.django_db
def test_a_newcomer_hears_of_a_live_once_a_day_at_most(ana, budi):
    session = shoot(ana, start(ana, "Garden letters"))
    assert offer(session) == 1
    assert inbox(budi) == ["A page is coming together, live: “Garden letters” by Ana"]
    assert inbox(ana) == []
    assert discovery.offer(str(session.pk), NOON) == 0  # told of already
    Notification.objects.update(created_at=NOON - dt.timedelta(hours=3))
    assert offer(session) == 0
    Notification.objects.update(created_at=NOON - dt.timedelta(hours=23))
    Notification.objects.update(live_session=None)
    assert offer(session) == 1


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("offset", "told"),
    [(-3 * 60, 1), (-4 * 60, 0), (8 * 60 + 59, 1), (9 * 60, 0), (5 * 60 + 30, 1)],
    ids=["9 AM", "8 AM", "8:59 PM", "9 PM", "half past five"],
)
def test_only_by_day_where_they_are(ana, budi, offset, told):
    phone(budi, offset)
    assert offer(shoot(ana, start(ana))) == told


@pytest.mark.django_db
def test_not_without_photos_or_from_someone_unknown_or_reported(ana, budi):
    session = shoot(ana, start(ana), 2)
    assert offer(session) == 0
    shoot(ana, {"id": str(session.pk)}, 1)
    report = feed.report(budi.user, session.creation, reason="spam")
    assert offer(session) == 0
    report.delete()
    Hide.objects.all().delete()
    assert offer(session) == 1

    new = client_for("new@example.com", "new", name="New")
    Notification.objects.all().delete()
    assert offer(shoot(new, start(new))) == 0  # nothing shared before


@pytest.mark.django_db
def test_not_a_private_sensitive_or_finished_one(ana, budi):
    for extra in ({"visibility": "unlisted"}, {"sensitive": True}, {}):
        session = shoot(ana, start(ana, **extra))
        call(ana, "post", f"{LIVE}/{session.pk}/cancel/")
        if extra:
            LiveSession.objects.filter(pk=session.pk).update(ended_at=None)
        assert offer(session) == 0
        LiveSession.objects.filter(pk=session.pk).update(ended_at=NOON)


@pytest.mark.django_db
def test_not_who_switched_it_off_follows_enough_blocked_or_left(ana, budi):
    session = shoot(ana, start(ana))
    call(budi, "patch", SETTINGS, {"discover": False})
    assert offer(session) == 0
    call(budi, "patch", SETTINGS, {"discover": True})

    Device.objects.update(last_seen_at=NOON - dt.timedelta(days=40))
    assert offer(session) == 0
    phone(budi)

    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert offer(session) == 0
    call(budi, "delete", f"{FEED}/authors/ana/block/", status=204)

    for i in range(3):
        client_for(f"m{i}@example.com", f"maker{i}")
        call(budi, "post", f"{FEED}/authors/maker{i}/follow/")
    assert offer(session) == 0
    call(budi, "delete", f"{FEED}/authors/maker0/follow/", status=204)
    assert offer(session) == 1


@pytest.mark.django_db
def test_the_third_photo_sets_it_off(ana, budi, django_capture_on_commit_callbacks):
    session = start(ana)
    with (
        mock.patch("apps.notifications.tasks.offer_live.delay") as later,
        django_capture_on_commit_callbacks(execute=True),
    ):
        shoot(ana, session, 1)
    later.assert_called_once_with(session["id"])


# ------------------------------------------------------------------------- settings ----


@pytest.mark.django_db
def test_what_is_switched_off_stays_in_the_inbox_but_does_not_ring(ana, budi):
    everything = call(ana, "get", SETTINGS)
    assert set(everything.values()) == {True}
    assert call(ana, "patch", SETTINGS, {"reactions": False}) == everything | {"reactions": False}
    page = creation(ana, "Tuesday page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    assert len(inbox(ana)) == 2
    [rings] = services.wanted_on_phones(Notification.objects.filter(recipient=ana.user))
    assert rings.type == "followed"


@pytest.mark.django_db
def test_every_type_is_under_a_setting_but_a_moderators_word():
    assert set(Notification.Type) - set(services._SETTING) == {"taken_down"}


@pytest.mark.django_db
def test_a_live_push_shows_the_page_and_expires(ana, budi, settings):
    settings.PUBLIC_BASE_URL = "https://api.example.com"
    session = shoot(ana, start(ana, "Garden letters"))
    offer(session)
    told = [str(pk) for pk in Notification.objects.values_list("pk", flat=True)]
    with (
        mock.patch.object(tasks.push, "is_configured", return_value=True),
        mock.patch.object(tasks.push, "send") as send,
    ):
        tasks.send_push(told)
        [sent] = send.call_args_list
        assert sent.kwargs["title"] == "A page is coming together, live"
        assert sent.kwargs["body"] == "Garden letters by Ana"
        assert sent.kwargs["image"].startswith("https://api.example.com/")
        assert sent.kwargs["ttl"] == 3600
        assert sent.kwargs["channel"] == "moments"

        send.reset_mock()
        call(ana, "post", f"{LIVE}/{session.pk}/finish/")
        tasks.send_push(told)
        send.assert_not_called()  # over by then


# ----------------------------------------------------------------- makers to follow ----


@pytest.mark.django_db
def test_makers_to_follow_until_three(ana, budi):
    suggested = f"{FEED}/authors/suggested/?module=journaling"
    assert call(budi, "get", suggested) == []  # no photo to show yet
    take_photo(ana, creation(ana, "With a photo"))
    blurred = client_for("dewi@example.com", "dewi")
    take_photo(blurred, creation(blurred, "Blurred", sensitive=True))
    nameless = client_for("eka@example.com")
    take_photo(nameless, creation(nameless, "By nobody"))
    session = start(ana)
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")

    [maker] = call(budi, "get", suggested)
    assert (maker["handle"], maker["creations"], maker["lives"]) == ("ana", 3, 1)
    assert len(maker["photos"]) == 1
    assert call(ana, "get", suggested) == []  # not herself

    call(budi, "post", f"{FEED}/authors/ana/follow/")
    assert call(budi, "get", suggested) == []


@pytest.mark.django_db
def test_a_session_says_whether_i_follow_its_maker(ana, budi):
    session = start(ana)
    assert call(budi, "get", f"{LIVE}/{session['id']}/")["is_following"] is False
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    assert call(budi, "get", f"{LIVE}/{session['id']}/")["is_following"] is True


# -------------------------------------------------------------------- planned ones ----


@pytest.mark.django_db
def test_a_plan_is_told_to_followers_and_starts_for_who_asked(ana, budi):
    citra = client_for("citra@example.com", "citra", name="Citra")
    call(citra, "post", f"{FEED}/authors/ana/follow/")
    plan = call(ana, "post", PLANNED, {"name": "Part two", "starts_at": soon(0.5)}, 201)
    assert (plan["mine"], plan["waiting"], plan["reminded"]) == (True, 0, False)
    assert inbox(citra) == ["Ana plans to go live: “Part two”"]

    [seen] = call(budi, "get", f"{PLANNED}?module=journaling")
    assert (seen["name"], seen["mine"]) == ("Part two", False)
    for _ in range(2):
        seen = call(budi, "post", f"{PLANNED}{plan['id']}/remind/")
    assert (seen["waiting"], seen["reminded"]) == (1, True)
    call(citra, "post", f"{PLANNED}{plan['id']}/remind/")
    call(ana, "post", f"{PLANNED}{plan['id']}/remind/", status=400)

    session = start(ana, "Part two, really")  # about the time: it's that plan
    assert PlannedLive.objects.get().session_id is not None
    assert inbox(budi) == ["Ana starts now: “Part two, really”"]
    assert inbox(citra)[0] == "Ana starts now: “Part two, really”"
    assert len(inbox(citra)) == 2  # not "is live" as well
    assert call(budi, "get", PLANNED) == []
    assert session["is_live"]


@pytest.mark.django_db
def test_a_live_long_before_is_not_the_plan_unless_said(ana, budi):
    plan = call(ana, "post", PLANNED, {"name": "Tomorrow", "starts_at": soon()}, 201)
    session = start(ana, "Something else")
    assert len(call(budi, "get", PLANNED)) == 1
    call(ana, "post", f"{LIVE}/{session['id']}/cancel/")
    start(ana, "Tomorrow, today", planned=plan["id"])
    assert call(budi, "get", PLANNED) == []


@pytest.mark.django_db
def test_calling_off_tells_who_was_waiting(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    plan = call(ana, "post", PLANNED, {"name": "Part two", "starts_at": soon()}, 201)
    call(budi, "post", f"{PLANNED}{plan['id']}/remind/")
    call(budi, "delete", f"{PLANNED}{plan['id']}/", status=403)
    call(ana, "delete", f"{PLANNED}{plan['id']}/", status=204)
    assert inbox(budi) == ["Ana called off “Part two”"]
    assert call(budi, "get", PLANNED) == []


@pytest.mark.django_db
def test_when_and_how_many_can_be_planned(ana):
    for wrong in (soon(-1), soon(24 * 90)):
        call(ana, "post", PLANNED, {"name": "No", "starts_at": wrong}, 400)
    for i in range(5):
        call(ana, "post", PLANNED, {"name": f"{i}", "starts_at": soon(24 + i)}, 201)
    call(ana, "post", PLANNED, {"name": "Sixth", "starts_at": soon()}, 400)
    assert [p["name"] for p in call(ana, "get", PLANNED)] == ["0", "1", "2", "3", "4"]


@pytest.mark.django_db
def test_blocked_people_see_no_plans_and_an_old_one_is_gone(ana, budi):
    call(ana, "post", PLANNED, {"name": "Part two", "starts_at": soon()}, 201)
    call(ana, "post", f"{FEED}/authors/budi/block/", status=204)
    assert call(budi, "get", PLANNED) == []
    call(ana, "delete", f"{FEED}/authors/budi/block/", status=204)
    assert len(call(budi, "get", PLANNED)) == 1
    PlannedLive.objects.update(starts_at=timezone.now() - dt.timedelta(minutes=61))
    assert call(budi, "get", PLANNED) == []


@pytest.mark.django_db
def test_the_maker_hears_a_little_before_once(ana, budi):
    plan = call(ana, "post", PLANNED, {"name": "Part two", "starts_at": soon()}, 201)
    call(budi, "post", f"{PLANNED}{plan['id']}/remind/")
    assert plans.tell_makers() == 0
    PlannedLive.objects.update(starts_at=timezone.now() + dt.timedelta(minutes=10))
    assert (plans.tell_makers(), plans.tell_makers()) == (1, 0)
    assert inbox(ana) == ["Almost time to go live: “Part two”. Someone is waiting"]


@pytest.mark.django_db
def test_plans_go_with_the_account(ana, budi):
    plan = call(ana, "post", PLANNED, {"name": "Part two", "starts_at": soon()}, 201)
    call(budi, "post", f"{PLANNED}{plan['id']}/remind/")
    call(budi, "patch", SETTINGS, {"live": False})
    for client in (budi, ana):
        call(client, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not PlannedLive.objects.exists()
