"""What somebody did without a connection counts as of when they did it, also when their
phone tells it hours later."""

import datetime as dt
import uuid

import pytest
from django.utils import timezone
from rest_framework.test import APIClient

from apps.comments.models import Comment
from apps.live.models import LiveSession, LiveUpdate, PlannedLive
from apps.notifications.models import Notification
from tests.test_feed import FEED, call, client_for, creation
from tests.test_live import LIVE, start
from tests.test_live_newcomers import PLANNED, soon
from tests.test_notifications import NOTIFICATIONS, inbox

pytestmark = pytest.mark.django_db


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def ago(**long: float) -> dt.datetime:
    return timezone.now() - dt.timedelta(**long)


def test_a_comment_changed_in_time_counts_when_its_told_later(ana, budi):
    page = creation(ana, "Tuesday page")
    said = call(budi, "post", f"{FEED}/{page['id']}/comments/", {"text": "Lovley"}, 201)
    Comment.objects.update(created_at=ago(hours=3))
    url = f"{FEED}/comments/{said['id']}/"
    call(budi, "patch", url, {"text": "Lovely"}, 400)
    late = {"text": "Lovely", "occurred_at": ago(hours=2, minutes=40).isoformat()}
    call(budi, "patch", url, late, 400)  # it was too late then already
    changed = call(budi, "patch", url, late | {"occurred_at": ago(minutes=170).isoformat()})
    assert changed["text"] == "Lovely"
    assert changed["edited_at"] < ago(hours=2).isoformat()


def test_what_came_after_i_read_them_all_stays_unread(ana, budi):
    page = creation(ana, "Tuesday page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    Notification.objects.update(created_at=ago(hours=2))
    call(budi, "post", f"{FEED}/{page['id']}/collect/")
    read = f"{NOTIFICATIONS}/read/"
    call(ana, "post", read, {"occurred_at": ago(hours=1).isoformat()}, 204)
    assert inbox(ana, "?unread=true") == ["Budi collected “Tuesday page”"]
    # These are the ones, whenever the clock of the phone says it was.
    [newest, _older] = call(ana, "get", f"{NOTIFICATIONS}/")["results"]
    body = {"ids": [newest["id"]], "occurred_at": ago(days=1).isoformat()}
    call(ana, "post", read, body, 204)
    assert inbox(ana, "?unread=true") == []


def ended(client: APIClient, how: str, when: dt.datetime) -> LiveSession:
    session = start(client)
    LiveSession.objects.filter(pk=session["id"]).update(started_at=ago(hours=5))
    # Something every so often: a pause counts for half an hour at most.
    LiveUpdate.objects.bulk_create(
        LiveUpdate(session_id=session["id"], note="glue", created_at=ago(minutes=300 - 20 * n))
        for n in range(1, 6)
    )
    body = {"occurred_at": when.isoformat()}
    assert call(client, "post", f"{LIVE}/{session['id']}/{how}/", body)["is_live"] is False
    return LiveSession.objects.get(pk=session["id"])


def test_a_live_ends_when_it_ended_not_when_its_told(ana, budi):
    three = ago(hours=3)
    session = ended(ana, "finish", three)
    assert session.ended_at == three
    assert round(session.active_minutes()) == 120
    [card] = call(budi, "get", f"{FEED}/")["results"]
    assert card["name"] == "Tuesday page"

    assert ended(ana, "cancel", three).ended_at == three
    # Whatever the clock of the phone says: not before it began, nor in what's to come.
    early = ended(ana, "cancel", ago(days=400))
    assert early.ended_at == early.started_at
    assert (ended(ana, "cancel", ago(hours=-9)).ended_at or ago()) <= timezone.now()


def test_a_plan_is_made_once(ana, budi):
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    plan = {"id": str(uuid.uuid7()), "name": "Part two", "starts_at": soon(1)}
    assert call(ana, "post", PLANNED, plan, 201)["id"] == plan["id"]
    call(ana, "post", PLANNED, plan, 409)
    # Told again when its time has passed: it's there, and that's all there's to say.
    PlannedLive.objects.update(starts_at=ago(minutes=5))
    call(ana, "post", PLANNED, plan | {"starts_at": ago(minutes=5).isoformat()}, 409)
    assert inbox(budi) == ["Ana plans to go live: “Part two”"]
    call(ana, "post", PLANNED, plan | {"id": "no"}, 400)
