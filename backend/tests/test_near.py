"""What's shown first to whom: from around them, unless what's from elsewhere is a lot newer."""

import random
import uuid
from base64 import urlsafe_b64encode
from datetime import UTC, datetime, timedelta

import pytest
from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.utils import timezone
from rest_framework.test import APIClient

from apps.activity.models import Activity
from apps.activity.queries import Ranked, apart
from apps.collection.models import Item
from apps.feed.models import Follow, TagFollow
from apps.live.models import LiveSession
from apps.users.models import Profile, User
from apps.users.places import country_of
from tests.test_feed import call, client_for

ACTIVITY, LIVE = "/api/v1/activity/", "/api/v1/live/"
HOUR, DAY = timedelta(hours=1), timedelta(days=1)


def person(name: str, country: str = "", language: str = "") -> User:
    user = User.objects.create(email=f"{name}@example.com", name=name)
    Profile.objects.create(user=user, handle=name, country=country, language=language)
    return user


def shares(user: User, name: str, ago: timedelta, tag: str = "") -> Activity:
    at = timezone.now() - ago
    page = Item.objects.create(
        owner=user, module="journaling", kind="creation", name=name, visibility="public",
        published_at=at,
    )  # fmt: skip
    if tag:
        page.tags.add(tag)
    return Activity.objects.create(
        actor=user, module="journaling", type="published", item=page, occurred_at=at
    )


@pytest.fixture
def rani(db) -> APIClient:
    """From Indonesia."""
    client = client_for("rani@example.com", "rani")
    Profile.objects.filter(handle="rani").update(country="ID", language="id")
    return client


def names(client: APIClient, query: str = "?sort=for_you") -> list[str]:
    """All of it, page by page."""
    found, url = [], ACTIVITY + query
    while url:
        page = call(client, "get", url)
        found += [one["creation"]["name"] for one in page["results"]]
        url = page["next"]
    return found


@pytest.mark.django_db
def test_from_their_own_country_first_unless_it_is_a_lot_older(rani):
    shares(person("jerman", "DE", "de"), "an hour ago in Germany", HOUR)
    sari = person("sari", "ID", "id")
    shares(sari, "two days ago in Indonesia", 2 * DAY)
    shares(sari, "five days ago in Indonesia", 5 * DAY)
    shares(person("malay", "MY", "id"), "half a day ago, my language", DAY / 2)

    assert names(rani) == [
        "two days ago in Indonesia",
        "half a day ago, my language",
        "an hour ago in Germany",
        "five days ago in Indonesia",
    ]
    # The newest first, wherever it's from: as the apps out there ask it.
    assert names(rani, "") == [
        "an hour ago in Germany",
        "half a day ago, my language",
        "two days ago in Indonesia",
        "five days ago in Indonesia",
    ]


@pytest.mark.django_db
def test_whom_and_what_they_follow_is_near_wherever_it_is(rani):
    me = User.objects.get(email="rani@example.com")
    far, tagged, other = person("far", "PL"), person("tagged", "JP"), person("other", "FR")
    shares(other, "new", HOUR)
    shares(other, "newer", HOUR / 2)
    shares(far, "followed", 2 * DAY)
    shares(tagged, "with my hashtag", 2 * DAY + HOUR, tag="washi")
    shares(tagged, "without it", 2 * DAY)
    Follow.objects.create(follower=me, followed=far)
    TagFollow.objects.create(user=me, name="washi")
    assert names(rani) == ["followed", "with my hashtag", "newer", "new", "without it"]


@pytest.mark.django_db
def test_who_has_no_country_yet_sees_the_newest_first(rani):
    Profile.objects.filter(handle="rani").update(country="", language="")
    shares(person("nowhere"), "old", 2 * DAY)
    shares(person("jerman", "DE", "de"), "new", HOUR)
    assert names(rani) == ["new", "old"]


@pytest.mark.django_db
def test_what_does_not_fit_is_said(rani):
    call(rani, "get", f"{ACTIVITY}?sort=nearest", status=400)
    for said in ("nowhen", "-1", "0~2026~x~~1", "0~2026-01-01T00:00:00~{0}~{0}~1", "1~2"):
        cursor = urlsafe_b64encode(said.format(uuid.uuid4()).encode()).decode()
        call(rani, "get", f"{ACTIVITY}?sort=for_you&cursor={cursor}", status=404)
    call(rani, "get", f"{ACTIVITY}?sort=for_you&cursor=a", status=404)
    call(rani, "get", f"{ACTIVITY}?sort=for_you&cursor=é", status=404)


@pytest.mark.django_db
@pytest.mark.parametrize("seed", range(4))
def test_page_by_page_it_is_all_there_once_and_in_order(rani, seed, monkeypatch):
    monkeypatch.setattr("apps.activity.queries.AT_ONCE", 20)
    monkeypatch.setattr("apps.activity.queries.IN_A_ROW", 1000)  # the order alone
    dice = random.Random(seed)  # noqa: S311
    makers = [
        (person(f"p{n}", *where), n)
        for n, where in enumerate([("ID", "id"), ("MY", "id"), ("DE", "de"), ("US", "en")])
    ]
    counts_as = {}
    for n in range(60):
        maker, which = dice.choice(makers)
        # Bunches of them, long silences, and some at the very same moment.
        ago = timedelta(hours=dice.choice([1, 2, 5, 30, 71, 72, 73, 100, 400]) + dice.randrange(3))
        one = shares(maker, f"{n}", ago)
        Activity.objects.filter(pk=one.pk).update(
            occurred_at=datetime(2026, 12, 30, tzinfo=UTC) - ago
        )
        counts_as[f"{n}"] = -ago + [3 * DAY, DAY, 0 * DAY, 0 * DAY][which]
    for size in (3, 7, 50):
        seen = names(rani, f"?sort=for_you&page_size={size}")
        assert len(seen) == len(set(seen)) == 60
        moments = [counts_as[name] for name in seen]
        assert moments == sorted(moments, reverse=True)


@pytest.mark.django_db
def test_nobody_fills_the_feed_alone(rani, monkeypatch):
    busy, calm = person("busy", "ID"), person("calm", "ID")
    for n in range(7):
        shares(busy, f"b{n}", timedelta(minutes=n))
    for n in range(2):
        shares(calm, f"c{n}", HOUR + timedelta(minutes=n))
    assert names(rani) == ["b0", "b1", "c0", "b2", "b3", "c1", "b4", "b5", "b6"]
    # Also when all of a page would be theirs, and where two pages meet.
    for size in (1, 2, 4):
        assert names(rani, f"?sort=for_you&page_size={size}") == names(rani)
    # And where one hundred meets the next: here they're four at a time.
    monkeypatch.setattr("apps.activity.queries.AT_ONCE", 4)
    assert names(rani) == ["b0", "b1", "b2", "b3", "c0", "b4", "b5", "b6", "c1"]


def test_apart_goes_on_from_what_came_before():
    a, b = uuid.uuid4(), uuid.uuid4()
    rows = [Ranked(timezone.now(), uuid.uuid4(), who) for who in (a, a, b, b, b)]

    def whose(*before) -> list[uuid.UUID]:
        return [one.actor for one in apart(rows, *before)[0]]

    assert whose(a, 2) == [b, a, a, b, b]
    assert whose(a, 1) == [a, b, a, b, b]
    assert whose() == [a, a, b, b, b]
    assert apart(rows)[1:] == (b, 3)


@pytest.mark.django_db
def test_as_many_questions_for_a_long_page_as_for_a_short_one(rani):
    makers = [person(f"p{n}", "ID" if n % 2 else "DE") for n in range(6)]
    for n in range(40):
        shares(makers[n % 6], f"{n}", n * HOUR)
    with CaptureQueriesContext(
        connection,
    ) as few:
        names(rani, "?sort=for_you&page_size=40")
    call(rani, "get", f"{ACTIVITY}?sort=for_you&page_size=5")
    with CaptureQueriesContext(connection) as short:
        call(rani, "get", f"{ACTIVITY}?sort=for_you&page_size=5")
    assert len(few) <= len(short) + 1


@pytest.mark.django_db
def test_live_from_around_them_comes_first(rani):
    for n, (name, country) in enumerate([("jerman", "DE"), ("sari", "ID"), ("japan", "JP")]):
        maker = person(name, country)
        page = Item.objects.create(
            owner=maker, module="journaling", kind="creation", name=name, visibility="public"
        )
        session = LiveSession.objects.create(owner=maker, creation=page)
        LiveSession.objects.filter(pk=session.pk).update(started_at=timezone.now() - n * HOUR)
    assert [one["name"] for one in call(rani, "get", LIVE)] == [
        "sari",
        "jerman",
        "japan",
    ]


@pytest.mark.django_db
def test_the_phone_tells_where_they_are(rani):
    def tell(zone: str, language: str) -> tuple[str, str]:
        phone = {"token": "t", "platform": "android", "zone": zone}
        answer = rani.post(
            "/api/v1/notifications/devices/", phone, format="json", HTTP_ACCEPT_LANGUAGE=language
        )
        assert answer.status_code == 204
        me = Profile.objects.get(handle="rani")
        return me.country, me.language

    assert tell("Asia/Makassar", "id") == ("ID", "id")
    assert tell("Europe/Berlin", "de") == ("DE", "de")
    assert tell("", "ms") == ("DE", "de")  # an app that doesn't say so
    assert tell("Mars/Olympus", "ms") == ("DE", "de")
    with CaptureQueriesContext(connection) as asked:
        tell("Asia/Calcutta", "ms")
        tell("Asia/Kolkata", "ms")
    assert sum('UPDATE "users_profile"' in one["sql"] for one in asked) == 1


@pytest.mark.parametrize(
    ("zone", "country"),
    [
        ("Asia/Jakarta", "ID"),
        ("Asia/Jayapura", "ID"),
        ("Asia/Saigon", "VN"),
        ("Europe/Oslo", "NO"),
        ("Europe/Kiev", "UA"),
        ("America/Buenos_Aires", "AR"),
        ("Singapore", "SG"),
        ("UTC", ""),
        ("", ""),
    ],
)
def test_the_country_of_a_clock(zone, country):
    assert country_of(zone) == country
