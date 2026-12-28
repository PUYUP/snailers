"""The challenge of the week."""

import datetime as dt
from importlib import import_module

import pytest
from django.apps import apps
from django.core.exceptions import ValidationError
from django.utils import timezone
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.feed import challenges
from apps.feed.models import Challenge, ChallengeWeek
from apps.users.models import User

pytestmark = pytest.mark.django_db

LANGUAGES = {"en", "id", "ms", "ja", "ko", "zh-hant", "th", "de", "fr", "es", "pt-br", "it", "pl"}


@pytest.fixture(autouse=True)
def themes() -> None:
    """As the migration adds them: tests that empty the database take them away."""
    import_module("apps.feed.migrations.0007_challenge_themes").add(apps, None)


def client(user: User) -> APIClient:
    api = APIClient()
    api.force_authenticate(user)
    return api


@pytest.fixture
def ani() -> User:
    return User.objects.create_user(email="ani@example.com", password="x")


def share(owner: User, tag: str, at: dt.datetime | None = None) -> Item:
    item = Item.objects.create(
        owner=owner,
        kind=Item.Kind.CREATION,
        name="Page",
        visibility=Item.Visibility.PUBLIC,
        published_at=at or timezone.now(),
    )
    item.tags.add(tag)
    return item


def test_a_year_of_themes_in_every_language() -> None:
    assert Challenge.objects.count() == 52
    for challenge in Challenge.objects.all():
        challenge.full_clean()
        assert set(challenge.words) == LANGUAGES
        assert challenge.tag.isascii()
        assert challenge.tag.isalnum()


def test_one_theme_a_week_and_never_the_same_soon() -> None:
    first = challenges.this_week()
    assert first is not None
    assert first.monday.weekday() == 0
    assert challenges.this_week() == first
    ChallengeWeek.objects.update(monday=first.monday - dt.timedelta(days=7))
    second = challenges.this_week()
    assert second is not None
    assert second.challenge != first.challenge


def test_chosen_by_hand_for_any_day_of_the_week() -> None:
    chosen = Challenge.objects.get(tag="butterflies")
    today = timezone.now().astimezone(dt.UTC).date()
    ChallengeWeek.objects.create(monday=today, challenge=chosen)
    week = challenges.this_week()
    assert week is not None
    assert week.challenge == chosen
    with pytest.raises(ValidationError):
        Challenge(tag="x", words={"id": {"title": "a", "text": "b"}}).full_clean()


def test_taking_part(ani: User) -> None:
    url = "/api/v1/feed/challenge/"
    before = client(ani).get(url, headers={"accept-language": "id"}).json()
    assert (before["joined"], before["people"]) == (False, 0)
    words = Challenge.objects.get(tag=before["tag"]).words
    assert before["title"] == words["id"]["title"]

    long_ago = timezone.now() - dt.timedelta(days=8)
    old = share(ani, before["tag"], at=long_ago)
    assert client(ani).get(url).json()["joined"] is False
    now = share(ani, before["tag"])
    after = client(ani).get(url).json()
    assert (after["joined"], after["people"], after["posts"]) == (True, 1, 1)

    shared = client(ani).get("/api/v1/feed/").json()["results"]
    marks = {item["id"]: item["challenge"] for item in shared}
    assert marks == {str(old.pk): None, str(now.pk): words["en"]["title"]}
