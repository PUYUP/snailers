"""A word of our own now and then, and a bell for whenever a maker goes live."""

import datetime as dt
from unittest import mock

import pytest
from django.utils import translation
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.feed.models import Challenge
from apps.live.models import LiveBell
from apps.notifications import reminders, services, tasks, texts
from apps.notifications.models import Device, Notification
from tests.test_feed import FEED, call, client_for, creation
from tests.test_live import LIVE, start
from tests.test_notifications import NOTIFICATIONS, inbox

SETTINGS = f"{NOTIFICATIONS}/settings/"
# Six in the evening in Jakarta. The first is a Friday, and in the first days of a month.
FIRST = dt.datetime(2027, 1, 1, 11, 8, tzinfo=dt.UTC)
FRIDAY = dt.datetime(2027, 1, 15, 11, 8, tzinfo=dt.UTC)
JAKARTA = 7 * 60


def phone(client: APIClient, seen: dt.datetime, *, offset: int = JAKARTA, **more: object) -> None:
    body = {"token": client.user.email, "platform": "android", "utc_offset": offset}  # type: ignore[attr-defined]
    more = {"reminds": True, **more}
    call(client, "post", f"{NOTIFICATIONS}/devices/", body | more, 204)
    Device.objects.filter(token=client.user.email).update(app="journaling", last_seen_at=seen)  # type: ignore[attr-defined]


def made_in_december(client: APIClient, times: int) -> None:
    for _ in range(times):
        page = creation(client, "Page")
        Item.objects.filter(pk=page["id"]).update(
            published_at=dt.datetime(2026, 12, 5, tzinfo=dt.UTC)
        )


@pytest.fixture
def ana(db) -> APIClient:
    client = client_for("ana@example.com", "ana", name="Ana")
    phone(client, FIRST)
    return client


@pytest.fixture
def theme(db) -> Challenge:
    Challenge.objects.all().delete()
    words = {
        "en": {"title": "Rainy day", "text": "Go"},
        "id": {"title": "Hari hujan", "text": "Ayo"},
    }
    return Challenge.objects.create(tag="rainyday", words=words)


@pytest.fixture(autouse=True)
def clock():
    """`remind(now)` looks up the week of the real clock otherwise."""
    with mock.patch("apps.feed.challenges.timezone.now") as now:
        now.return_value = FRIDAY
        yield now


def told_at(now: dt.datetime) -> int:
    told = reminders.remind(now)
    Notification.objects.filter(created_at__gt=now).update(created_at=now)
    if told:
        newest = Notification.objects.order_by("-pk")[:told]
        Notification.objects.filter(pk__in=[one.pk for one in newest]).update(created_at=now)
    return told


def test_the_book_of_last_month_once(ana):
    made_in_december(ana, 2)
    assert told_at(FIRST) == 0  # hardly a book
    made_in_december(ana, 1)
    assert told_at(FIRST - dt.timedelta(hours=1)) == 0  # five o'clock
    assert told_at(FIRST) == 1
    [one] = call(ana, "get", f"{NOTIFICATIONS}/")["results"]
    assert one["text"] == "Your journal book of December is ready to look at"
    assert (one["type"], one["month"], one["tag"], one["module"]) == (
        "month_book",
        "2026-12",
        None,
        "journaling",
    )
    assert told_at(FIRST + dt.timedelta(days=5)) == 0  # within the week
    assert told_at(FIRST + dt.timedelta(days=9)) == 0  # not in the first days any more


def test_a_book_comes_again_next_month(ana):
    made_in_december(ana, 3)
    assert told_at(FIRST) == 1
    Item.objects.update(published_at=dt.datetime(2027, 1, 5, tzinfo=dt.UTC))
    Device.objects.update(last_seen_at=dt.datetime(2027, 1, 30, tzinfo=dt.UTC))
    assert told_at(dt.datetime(2027, 2, 1, 11, 8, tzinfo=dt.UTC)) == 1
    assert Notification.objects.latest("pk").payload == {"month": "2027-01"}


def test_the_challenge_on_friday_for_who_has_been_away(ana, theme):
    assert told_at(FRIDAY - dt.timedelta(days=1)) == 0
    phone(ana, FRIDAY - dt.timedelta(hours=30))
    assert told_at(FRIDAY) == 0  # here yesterday
    phone(ana, FRIDAY - dt.timedelta(days=40))
    assert told_at(FRIDAY) == 0  # gone
    phone(ana, FRIDAY - dt.timedelta(days=4))
    assert told_at(FRIDAY) == 1
    assert inbox(ana) == ["This week's challenge: Rainy day"]
    assert told_at(FRIDAY) == 0
    assert told_at(FRIDAY + dt.timedelta(days=7)) == 1  # next week, still away
    one = Notification.objects.latest("pk")
    with translation.override("id"):
        assert texts.headline(one)[1] == "Hari hujan · #rainyday"
    with translation.override("ko"):  # no words of it in Korean here
        assert texts.headline(one)[1] == "Rainy day · #rainyday"


def test_not_who_takes_part_or_heard_from_someone_else(ana, theme):
    phone(ana, FRIDAY - dt.timedelta(days=4))
    page = creation(ana, "Rain", tags=["rainyday"])
    Item.objects.filter(pk=page["id"]).update(published_at=FRIDAY - dt.timedelta(days=3))
    assert told_at(FRIDAY) == 0
    Item.objects.update(published_at=FRIDAY - dt.timedelta(days=20))

    budi = client_for("budi@example.com", "budi", name="Budi")
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    Notification.objects.update(created_at=FRIDAY - dt.timedelta(days=1))
    assert told_at(FRIDAY) == 0
    Notification.objects.update(created_at=FRIDAY - dt.timedelta(days=5))
    assert told_at(FRIDAY) == 1


def test_not_who_switched_it_off_or_whose_app_has_no_switch(ana, theme):
    away = FRIDAY - dt.timedelta(days=4)
    phone(ana, away)
    assert call(ana, "patch", SETTINGS, {"reminders": False})["reminders"] is False
    assert told_at(FRIDAY) == 0
    call(ana, "patch", SETTINGS, {"reminders": True})
    body = {"token": "ana@example.com", "platform": "android", "utc_offset": JAKARTA}
    call(ana, "post", f"{NOTIFICATIONS}/devices/", body, 204)  # as the app before this one does
    Device.objects.update(last_seen_at=away, app="journaling")
    assert told_at(FRIDAY) == 0


@pytest.mark.parametrize(
    ("offset", "utc"),
    [(14 * 60, 4), (12 * 60, 6), (-12 * 60, 30), (5 * 60 + 30, 13), (-5 * 60, 23)],
)
def test_in_the_evening_wherever_they_are(ana, theme, offset, utc):
    friday = dt.datetime(2027, 1, 15, tzinfo=dt.UTC)
    phone(ana, friday - dt.timedelta(days=4), offset=offset)
    hours = [
        hour
        for hour in range(-24, 60)
        if told_at(friday + dt.timedelta(hours=hour, minutes=8))
        and Notification.objects.all().delete()[0] != 0
    ]
    assert hours == [utc]


def test_only_the_phones_that_know_it_are_rung(ana, theme, django_capture_on_commit_callbacks):
    phone(ana, FRIDAY - dt.timedelta(days=4))
    old = Device.objects.create(user=ana.user, token="old", platform="android", app="journaling")
    Device.objects.filter(pk=old.pk).update(last_seen_at=FRIDAY - dt.timedelta(days=9))
    sent = []
    with (
        mock.patch("apps.notifications.push.is_configured", return_value=True),
        mock.patch("apps.notifications.push.send", side_effect=lambda *a, **k: sent.append((a, k))),
        django_capture_on_commit_callbacks(execute=True),
        mock.patch("apps.notifications.reminders.timezone.now", return_value=FRIDAY),
    ):
        tasks.remind()
    [((token,), message)] = sent
    assert (token, message["title"]) == ("ana@example.com", "This week's challenge")
    assert message["body"] == "Rainy day · #rainyday"
    assert (message["data"]["type"], message["data"]["tag"]) == ("this_week", "rainyday")


def test_reminders_are_a_setting_and_a_type():
    assert {"month_book", "this_week"} == services.REMINDERS


# ----------------------------------------------------------------------------- the bell ----


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def bell(client: APIClient, handle: str, *, on: bool = True) -> bool:
    way, answers = ("post", 200) if on else ("delete", 204)
    call(client, way, f"{FEED}/authors/{handle}/bell/", status=answers)
    return call(client, "get", f"{FEED}/authors/{handle}/")["live_bell"]


def test_a_bell_rings_when_they_go_live_and_not_for_the_rest(ana, budi):
    assert call(budi, "get", f"{FEED}/authors/ana/")["live_bell"] is False
    assert bell(budi, "ana")
    assert bell(budi, "ana")
    creation(ana, "Shared")
    assert inbox(budi) == []
    session = start(ana, "Garden")
    assert inbox(budi) == ["Ana starts now: “Garden”"]
    assert call(budi, "get", f"{FEED}/authors/ana/")["follower_count"] == 0
    call(ana, "post", f"{LIVE}/{session['id']}/cancel/")
    assert inbox(budi) == []  # called off, it's only hers

    assert not bell(budi, "ana", on=False)
    start(ana, "Another")
    assert inbox(budi) == []
    call(ana, "post", f"{FEED}/authors/ana/bell/", status=400)


def test_following_takes_the_place_of_the_bell(ana, budi):
    bell(budi, "ana")
    assert call(budi, "post", f"{FEED}/authors/ana/follow/")["live_bell"] is False
    assert not bell(budi, "ana")
    start(ana, "Garden")
    assert inbox(budi) == ["Ana is live: “Garden”"]


def test_a_private_session_is_told_of_once_it_is_shown(ana, budi):
    citra = client_for("citra@example.com", "citra", name="Citra")
    bell(budi, "ana")
    call(citra, "post", f"{FEED}/authors/ana/follow/")
    session = start(ana, "Garden", visibility="private")
    assert inbox(budi) == inbox(citra) == []
    for visibility in ("public", "private", "public"):
        call(ana, "patch", f"{LIVE}/{session['id']}/", {"visibility": visibility})
    assert inbox(budi) == ["Ana starts now: “Garden”"]
    assert inbox(citra) == ["Ana is live: “Garden”"]


def test_no_bell_between_who_is_blocked(ana, budi):
    bell(budi, "ana")
    bell(ana, "budi")
    call(ana, "post", f"{FEED}/authors/budi/block/", status=204)
    assert LiveBell.objects.count() == 0
    call(budi, "post", f"{FEED}/authors/ana/bell/", status=404)
