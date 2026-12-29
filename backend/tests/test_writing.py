""" "Time to write", at an hour of their own."""

import datetime as dt
from unittest import mock

import pytest
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.journal.models import Page
from apps.notifications import texts, writing
from apps.notifications.models import Device, Notification, WritingReminder
from tests.test_feed import call, client_for, creation
from tests.test_notifications import NOTIFICATIONS

WRITING = f"{NOTIFICATIONS}/writing/"
DEVICES = f"{NOTIFICATIONS}/devices/"
JAKARTA = "Asia/Jakarta"
EVERY_DAY = [1, 2, 3, 4, 5, 6, 7]
# A Friday, eight in the evening in Jakarta.
EIGHT = dt.datetime(2027, 1, 15, 13, 0, tzinfo=dt.UTC)
MINUTE, DAY = dt.timedelta(minutes=1), dt.timedelta(days=1)


@pytest.fixture
def ana(db) -> APIClient:
    client = client_for("ana@example.com", "ana", name="Ana")
    call(client, "post", DEVICES, {"token": "phone", "platform": "android"}, 204)
    return client


@pytest.fixture(autouse=True)
def clock():
    with mock.patch("apps.notifications.writing.timezone.now") as now:
        now.return_value = EIGHT - dt.timedelta(hours=3)
        yield now


@pytest.fixture
def rung():
    """What the phones got: their tokens, and the words."""
    with (
        mock.patch("apps.notifications.push.is_configured", return_value=True),
        mock.patch("apps.notifications.push.send") as send,
    ):
        yield send


@pytest.fixture
def tell(django_capture_on_commit_callbacks):
    def at(now: dt.datetime) -> int:
        with django_capture_on_commit_callbacks(execute=True):
            return writing.tell(now)

    return at


def choose(client: APIClient, time: str = "20:00", *, status: int = 200, **more: object) -> dict:
    body = {"enabled": True, "time": time, "days": EVERY_DAY, "zone": JAKARTA, "utc_offset": 420}
    return call(client, "put", WRITING, body | more, status)


def due() -> dt.datetime | None:
    return WritingReminder.objects.get().next_at


def test_it_is_off_until_it_is_chosen(ana):
    asked = call(ana, "get", WRITING)
    assert asked == {
        "enabled": False,
        "time": "20:00",
        "days": EVERY_DAY,
        "unless_written": False,
        "next_at": None,
    }
    assert not WritingReminder.objects.exists()

    chosen = choose(ana, days=[5, 1, 5])
    assert (chosen["enabled"], chosen["time"], chosen["days"]) == (True, "20:00", [1, 5])
    assert chosen["next_at"] == "2027-01-15T13:00:00Z"  # today, a Friday
    assert call(ana, "get", WRITING) == chosen
    # Off, it's remembered.
    assert choose(ana, "21:15", enabled=False)["next_at"] is None
    assert call(ana, "get", WRITING)["time"] == "21:15"
    assert WritingReminder.objects.count() == 1


@pytest.mark.parametrize(
    "wrong",
    [
        {"time": "25:00"},
        {"time": "8pm"},
        {"days": []},
        {"days": [0]},
        {"days": [8]},
        {"days": "1"},
        {"utc_offset": 9000},
        {"zone": "x" * 65},
    ],
)
def test_nonsense_is_refused(ana, wrong):
    choose(ana, status=400, **wrong)
    assert not WritingReminder.objects.exists()


def test_the_phone_rings_at_that_minute_and_again_the_next_day(ana, rung, tell):
    choose(ana)
    assert tell(EIGHT - MINUTE) == 0
    assert tell(EIGHT) == 1
    [one] = rung.call_args_list
    assert one.args == ("phone",)
    assert one.kwargs["data"] == {"type": "time_to_write", "module": "journaling"}
    assert one.kwargs["tag"] == "time_to_write"
    assert one.kwargs["channel"] == "moments"
    assert tell(EIGHT + MINUTE) == 0
    assert due() == EIGHT + DAY
    assert tell(EIGHT + DAY + 5 * MINUTE) == 1
    assert not Notification.objects.exists()  # nothing in the inbox


def test_only_on_the_days_they_chose(ana, tell):
    choose(ana, days=[1, 3])  # Mondays and Wednesdays
    assert due() == EIGHT + 3 * DAY
    assert tell(EIGHT + 3 * DAY) == 1
    assert due() == EIGHT + 5 * DAY
    # On the day itself, but too late for it: next week.
    choose(ana, "09:00", days=[5])
    assert due() == dt.datetime(2027, 1, 22, 2, 0, tzinfo=dt.UTC)


def test_it_rings_whatever_they_wrote_unless_they_would_rather_not(ana, tell):
    choose(ana)
    made = Item.objects.get(pk=creation(ana, "Tuesday page")["id"])

    def written(at: dt.datetime) -> None:
        Item.objects.filter(pk=made.pk).update(created_at=at, updated_at=at, published_at=at)

    def said() -> str:
        return call(ana, "get", WRITING)["next_at"]

    written(EIGHT - dt.timedelta(hours=10))  # ten in the morning
    assert said() == "2027-01-15T13:00:00Z"
    assert tell(EIGHT) == 1

    # Then what they are told of the next one is so as well.
    chosen = choose(ana, unless_written=True)
    assert (chosen["unless_written"], chosen["next_at"]) == (True, "2027-01-16T13:00:00Z")
    assert said() == "2027-01-16T13:00:00Z"
    written(EIGHT - dt.timedelta(days=2))
    assert said() == "2027-01-15T13:00:00Z"
    written(EIGHT - dt.timedelta(hours=10))
    assert tell(EIGHT) == 0
    assert due() == EIGHT + DAY
    assert tell(EIGHT + DAY) == 1  # that was yesterday
    # Long after midnight is still the day before.
    written(EIGHT + DAY + dt.timedelta(hours=7))  # three in the morning
    assert tell(EIGHT + 2 * DAY) == 1

    # A page of a digital journal counts as well.
    page = Page.objects.create(owner=made.owner, key="page")
    Page.objects.filter(pk=page.pk).update(updated_at=EIGHT + 3 * DAY - MINUTE)
    assert tell(EIGHT + 3 * DAY) == 0


def test_who_writes_after_midnight_has_the_evening_before_in_mind(ana, tell):
    choose(ana, "00:30", unless_written=True)
    half_past = EIGHT + dt.timedelta(hours=4, minutes=30)
    assert due() == half_past
    made = creation(ana, "Late page")["id"]
    evening = half_past - dt.timedelta(hours=3)
    Item.objects.filter(pk=made).update(
        created_at=evening, updated_at=evening, published_at=evening
    )
    assert tell(half_past) == 0
    assert tell(half_past + DAY) == 1


def test_long_after_the_hour_it_is_left_out(ana, tell):
    choose(ana)
    assert tell(EIGHT + dt.timedelta(hours=2)) == 0
    assert due() == EIGHT + DAY
    # Nor for who isn't here any more.
    ana.user.is_active = False
    ana.user.save()
    assert tell(EIGHT + DAY) == 0


def test_eight_is_eight_where_they_are(ana):
    choose(ana)

    def phone(**more: object) -> None:
        call(ana, "post", DEVICES, {"token": "phone", "platform": "android", **more}, 204)

    phone(zone=JAKARTA, utc_offset=420)
    phone()  # an older app says nothing
    assert due() == EIGHT
    phone(zone="Asia/Tokyo", utc_offset=540)
    assert due() == EIGHT - dt.timedelta(hours=2)
    # A name nobody knows: by how far it's ahead.
    phone(zone="Mars/Base", utc_offset=480)
    assert due() == EIGHT - dt.timedelta(hours=1)
    # Off, it stays off.
    choose(ana, enabled=False)
    phone(zone="Asia/Tokyo", utc_offset=540)
    assert due() is None


def test_the_clock_that_is_put_forward_doesnt_move_it(ana, clock, tell):
    clock.return_value = dt.datetime(2027, 3, 27, 12, 0, tzinfo=dt.UTC)
    choose(ana, zone="Europe/Berlin", utc_offset=60)
    assert due() == dt.datetime(2027, 3, 27, 19, 0, tzinfo=dt.UTC)
    tell(due())
    assert due() == dt.datetime(2027, 3, 28, 18, 0, tzinfo=dt.UTC)  # summer time by then


def test_hundreds_at_the_same_minute_each_once(ana, rung, tell, django_assert_max_num_queries):
    choose(ana)
    mine = WritingReminder.objects.get()
    for i in range(writing.AT_ONCE + 5):
        other = client_for(f"u{i}@example.com", f"u{i}").user  # type: ignore[attr-defined]
        Device.objects.create(user=other, token=f"t{i}", platform="android", app="journaling")
        WritingReminder.objects.create(
            user=other,
            app="journaling",
            at=mine.at,
            days=mine.days,
            zone=JAKARTA,
            next_at=mine.next_at,
        )
    with django_assert_max_num_queries(25):
        assert tell(EIGHT) == writing.AT_ONCE + 6
    tokens = [one.args[0] for one in rung.call_args_list]
    assert len(tokens) == len(set(tokens)) == writing.AT_ONCE + 6


def test_each_phone_in_its_language_and_only_with_that_app(ana, rung, tell):
    choose(ana)
    Device.objects.create(user=ana.user, token="tablet", platform="ios", language="id")
    Device.objects.create(user=ana.user, token="bonsai", platform="android", app="bonsai")
    assert tell(EIGHT) == 1
    said = {one.args[0]: one.kwargs["title"] for one in rung.call_args_list}
    assert set(said) == {"phone", "tablet"}
    assert said["phone"] != said["tablet"]


def test_other_words_each_day_that_suit_the_hour():
    def week(hour: int) -> set[tuple[str, str]]:
        return {texts.time_to_write(dt.datetime(2027, 1, day, hour)) for day in range(1, 15)}

    assert len(week(7)) == 5
    assert len(week(13)) == 4
    assert len(week(20)) == 6
    assert week(13) < week(7)
    assert week(13) < week(20)
