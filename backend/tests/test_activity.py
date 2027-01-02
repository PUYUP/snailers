"""The shared activity stream: what gets recorded, who sees it, and each hobby's slice."""

import importlib
from datetime import timedelta

import pytest
from django.apps import apps as registry
from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.utils import timezone
from rest_framework.test import APIClient

from apps.activity.models import Activity
from apps.collection.models import Item
from apps.live.models import LiveSession
from tests.test_auth_flow import PASSWORD
from tests.test_feed import COLLECTION, FEED, call, client_for, creation

ACTIVITY = "/api/v1/activity"
LIVE = "/api/v1/live"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def stream(client: APIClient, query: str = "?module=journaling") -> list[tuple[str, str]]:
    return [
        (a["type"], a["creation"]["name"])
        for a in call(client, "get", f"{ACTIVITY}/{query}")["results"]
    ]


@pytest.mark.django_db
def test_a_published_creation_shows_with_its_card_while_it_stays_public(ana, budi):
    page = creation(ana, "Tuesday page")
    creation(ana, "Diary", visibility="private")
    [entry] = call(budi, "get", f"{ACTIVITY}/?module=journaling")["results"]
    assert (entry["type"], entry["module"], entry["actor"]["handle"]) == (
        "published",
        "journaling",
        "ana",
    )
    assert entry["creation"]["name"] == "Tuesday page"
    assert entry["creation"]["liked"] is False
    assert (entry["live_session_id"], entry["is_live"]) == (None, False)

    call(ana, "patch", f"{COLLECTION}/items/{page['id']}/", {"visibility": "private"})
    assert stream(budi) == []


@pytest.mark.django_db
def test_live_goes_in_once_when_it_starts_and_once_when_it_finishes(ana, budi):
    session = call(ana, "post", f"{LIVE}/", {"name": "Wednesday page", "visibility": "public"}, 201)
    [live] = call(budi, "get", f"{ACTIVITY}/?module=journaling")["results"]
    assert (live["type"], live["is_live"], live["live_session_id"]) == (
        "went_live",
        True,
        session["id"],
    )
    assert live["creation"]["published_at"] is None
    assert live["live_seconds"] is None  # still going

    call(ana, "patch", f"{LIVE}/{session['id']}/", {"status": "gluing washi"})
    LiveSession.objects.update(started_at=timezone.now() - timedelta(minutes=80))
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    assert stream(budi) == [("finished_live", "Wednesday page"), ("went_live", "Wednesday page")]
    entries = call(budi, "get", f"{ACTIVITY}/")["results"]
    assert [(e["is_live"], e["live_status"]) for e in entries] == [
        (False, "gluing washi"),
        (False, "gluing washi"),
    ]
    assert entries[0]["live_seconds"] // 60 == 80


@pytest.mark.django_db
def test_a_cancelled_session_is_a_draft_again(ana, budi):
    session = call(ana, "post", f"{LIVE}/", {"name": "Thursday page", "visibility": "public"}, 201)
    assert stream(budi) == [("went_live", "Thursday page")]
    call(ana, "post", f"{LIVE}/{session['id']}/cancel/")
    assert stream(budi) == []
    # Finished later on, it was made live after all.
    Item.objects.filter(pk=session["creation_id"]).update(published_at=timezone.now())
    assert stream(budi) == [("went_live", "Thursday page")]


@pytest.mark.django_db
def test_each_hobby_and_each_person_has_a_slice(ana, budi):
    creation(ana, "Tuesday page")
    catch = creation(ana, "Morning tilapia")
    Item.objects.filter(pk=catch["id"]).update(module="fishing")
    Activity.objects.filter(item_id=catch["id"]).update(module="fishing")
    creation(budi, "Budi's page")

    assert stream(ana, "?module=fishing") == [("published", "Morning tilapia")]
    assert stream(ana, "?module=journaling") == [
        ("published", "Budi's page"),
        ("published", "Tuesday page"),
    ]
    assert stream(ana, "?author=@budi") == [("published", "Budi's page")]
    call(ana, "get", f"{ACTIVITY}/?module=knitting", status=400)


@pytest.mark.django_db
def test_hidden_items_and_blocked_people_drop_out(ana, budi):
    first = creation(ana, "First")
    creation(ana, "Second")
    call(budi, "post", f"{FEED}/{first['id']}/hide/", status=204)
    assert stream(budi) == [("published", "Second")]
    call(budi, "post", f"{FEED}/authors/ana/block/", status=204)
    assert stream(budi) == []
    assert stream(ana) == [("published", "Second"), ("published", "First")]


@pytest.mark.django_db
def test_activities_go_with_the_account(ana):
    creation(ana, "Tuesday page")
    call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not Activity.objects.exists()


@pytest.mark.django_db
def test_backfill_records_the_past_once(ana, budi):
    creation(ana, "Old page")
    session = call(ana, "post", f"{LIVE}/", {"name": "Old live", "visibility": "public"}, 201)
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    Activity.objects.all().delete()  # as before the stream existed

    migration = importlib.import_module("apps.activity.migrations.0002_backfill")
    migration.backfill(registry, None)
    assert sorted(Activity.objects.values_list("type", "item__name")) == [
        ("finished_live", "Old live"),
        ("published", "Old page"),
        ("went_live", "Old live"),
    ]


@pytest.mark.django_db
def test_reading_the_stream_takes_the_same_queries_however_long_it_is(ana, budi):
    def count() -> int:
        with CaptureQueriesContext(connection) as queries:
            call(budi, "get", f"{ACTIVITY}/")
        return len(queries)

    creation(ana, "One")
    call(ana, "post", f"{LIVE}/", {"name": "Live one", "visibility": "public"}, 201)
    few = count()
    for name in ("Two", "Three", "Four"):
        creation(ana, name)
    assert count() == few
