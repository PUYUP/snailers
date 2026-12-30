import datetime as dt
import io
import json
import urllib.error
from typing import Any, cast
from unittest.mock import patch

import pytest
from django.utils import timezone

from apps.pro import plans, store, tasks
from apps.pro.models import Membership
from apps.users.models import User
from tests.factories import UserFactory

pytestmark = pytest.mark.django_db


def _someone() -> User:
    return cast(User, UserFactory())


AUTH = "a-long-made-up-secret"


@pytest.fixture(autouse=True)
def selling(settings: Any) -> None:
    settings.PRO_ON_SALE = True
    settings.REVENUECAT_SECRET_KEY = "sk_test"
    settings.REVENUECAT_WEBHOOK_AUTH = AUTH


@pytest.fixture
def me(api_client: Any) -> Any:
    user = _someone()
    api_client.force_authenticate(user)
    return user


def _stamp(moment: dt.datetime) -> str:
    return moment.astimezone(dt.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def _subscriber(until: dt.datetime, *, grace: dt.datetime | None = None, **more: Any) -> Any:
    ends = {
        "expires_date": _stamp(until),
        "grace_period_expires_date": _stamp(grace) if grace else None,
    }
    return {
        "entitlements": {
            "pro": {
                **ends,
                "product_identifier": "snailog_pro",
                "product_plan_identifier": "yearly",
            }
        },
        "subscriptions": {
            "snailog_pro": {
                **ends,
                "store": "play_store",
                "period_type": "normal",
                "unsubscribe_detected_at": None,
                **more,
            }
        },
    }


def _says(subscriber: Any) -> Any:
    """What RevenueCat answers, whatever it's asked."""
    body = json.dumps({"subscriber": subscriber}).encode()
    return patch("urllib.request.urlopen", side_effect=lambda *_, **__: io.BytesIO(body))


NOTHING: Any = {"entitlements": {}, "subscriptions": {}}
SOON = timezone.now().replace(microsecond=0) + dt.timedelta(days=30)


def test_a_purchase_shows_after_a_refresh(api_client: Any, me: Any) -> None:
    before = api_client.get("/api/v1/pro/").data
    assert (before["on_sale"], before["member"], before["until"]) == (True, False, None)
    assert before["customer"] == str(me.pk)

    with _says(_subscriber(SOON, period_type="trial")) as asked:
        after = api_client.post("/api/v1/pro/refresh/").data

    assert (after["member"], after["plan"], after["store"]) == (True, "yearly", "play_store")
    assert (after["renews"], after["trial"]) == (True, True)
    assert Membership.objects.get(user=me).until == SOON
    request = asked.call_args.args[0]
    assert request.full_url == f"https://api.revenuecat.com/v1/subscribers/{me.pk}"
    assert request.get_header("Authorization") == "Bearer sk_test"


def test_stopping_lasts_until_the_end(me: Any) -> None:
    with _says(_subscriber(SOON, unsubscribe_detected_at=_stamp(timezone.now()))):
        store.sync(me.pk)
    kept = plans.membership(me)
    assert kept is not None
    assert not kept.renews


def test_a_failed_payment_gets_its_extra_days(me: Any) -> None:
    ended = timezone.now() - dt.timedelta(days=1)
    with _says(_subscriber(ended, grace=SOON)):
        store.sync(me.pk)
    assert plans.is_member(me)


def test_a_renewal_may_come_a_little_late(me: Any) -> None:
    ended = timezone.now() - dt.timedelta(hours=1)
    kept = Membership.objects.create(user=me, until=ended, renews=True, store="play_store")
    assert plans.is_member(me)
    kept.renews = False
    kept.save()
    assert not plans.is_member(me)


def test_what_moved_to_another_account_is_gone_here_but_a_gift_stays(me: Any) -> None:
    given = Membership.objects.create(user=_someone(), until=SOON)
    Membership.objects.create(user=me, until=SOON, store="play_store")
    with _says(NOTHING):
        store.sync(me.pk)
        store.sync(given.pk)
    assert list(Membership.objects.all()) == [given]


def _with_sound(until: dt.datetime, *, pro: dt.datetime | None = None) -> Any:
    """PRO + Sound, perhaps after PRO alone."""
    subscriber = _subscriber(pro or until)
    ends = {"expires_date": _stamp(until), "grace_period_expires_date": None}
    bought = {**ends, "product_identifier": "snailog_pro_sound"}
    subscriber["entitlements"]["pro_sound"] = {**bought, "product_plan_identifier": "monthly"}
    if pro is None:
        subscriber["entitlements"]["pro"] = subscriber["entitlements"]["pro_sound"]
    subscriber["subscriptions"]["snailog_pro_sound"] = {
        **ends,
        "store": "play_store",
        "period_type": "normal",
        "unsubscribe_detected_at": None,
    }
    return subscriber


def test_pro_and_sound_is_all_of_pro_and_the_cloud(api_client: Any, me: Any, settings: Any) -> None:
    settings.SOUND_ON_SALE = True
    with _says(_with_sound(SOON)):
        after = api_client.post("/api/v1/pro/refresh/").data
    assert (after["member"], after["sound"], after["plan"]) == (True, True, "monthly")
    assert after["sound_on_sale"] is True

    # From one to the other, either way: what's over is only what's over.
    later = SOON + dt.timedelta(days=300)
    with _says(_with_sound(timezone.now() - dt.timedelta(days=2), pro=later)):
        after = api_client.post("/api/v1/pro/refresh/").data
    assert (after["member"], after["sound"], after["plan"]) == (True, False, "yearly")
    with _says(_with_sound(later, pro=timezone.now() - dt.timedelta(days=2))):
        after = api_client.post("/api/v1/pro/refresh/").data
    assert (after["member"], after["sound"], after["plan"]) == (True, True, "monthly")


def test_sound_on_top_of_a_longer_gift(me: Any) -> None:
    Membership.objects.create(user=me, until=SOON + dt.timedelta(days=300))
    assert not plans.keeps_sound(me)
    with _says(_with_sound(SOON)):
        store.sync(me.pk)
    kept = Membership.objects.get()
    assert (kept.store, kept.sound_until) == ("", SOON)
    assert plans.keeps_sound(me)


def test_a_longer_gift_isnt_cut_short_by_a_purchase(me: Any) -> None:
    Membership.objects.create(user=me, until=SOON + dt.timedelta(days=300))
    with _says(_subscriber(SOON)):
        store.sync(me.pk)
    assert Membership.objects.get().store == ""


def test_the_store_away(api_client: Any, me: Any) -> None:
    with patch("urllib.request.urlopen", side_effect=urllib.error.URLError("no")):
        assert api_client.post("/api/v1/pro/refresh/").status_code == 503


def test_events_ask_about_everyone_in_them(api_client: Any) -> None:
    old, new = _someone(), _someone()
    event = {
        "type": "TRANSFER",
        "transferred_from": [str(old.pk), "$RCAnonymousID:1"],
        "transferred_to": [str(new.pk), "00000000-0000-0000-0000-000000000001"],
    }
    with patch.object(tasks.sync, "delay") as delay:
        for wrong in ({}, {"HTTP_AUTHORIZATION": "guess"}):
            refused = api_client.post("/api/v1/pro/events/", {"event": event}, **wrong)
            assert refused.status_code == 403
        delay.assert_not_called()
        answer = api_client.post("/api/v1/pro/events/", {"event": event}, HTTP_AUTHORIZATION=AUTH)
        assert answer.status_code == 200
        odds: list[Any] = [{}, [], {"event": None}, {"event": {"type": "TEST", "aliases": None}}]
        for odd in odds:
            assert (
                api_client.post("/api/v1/pro/events/", odd, HTTP_AUTHORIZATION=AUTH).status_code
                == 200
            )
    assert {call.args[0] for call in delay.call_args_list} == {str(old.pk), str(new.pk)}


def test_no_events_without_a_secret(api_client: Any, settings: Any) -> None:
    settings.REVENUECAT_WEBHOOK_AUTH = ""
    answer = api_client.post("/api/v1/pro/events/", {}, HTTP_AUTHORIZATION="")
    assert answer.status_code == 404


def test_asks_again_about_who_should_have_renewed(me: Any) -> None:
    ended = timezone.now() - dt.timedelta(hours=1)
    Membership.objects.create(user=me, until=ended, renews=True, store="play_store")
    Membership.objects.create(user=_someone(), until=ended, renews=False)
    with patch.object(tasks.sync, "delay") as delay:
        tasks.check_ended()
    delay.assert_called_once_with(str(me.pk))


def test_not_on_sale_everyone_has_everything(api_client: Any, me: Any, settings: Any) -> None:
    settings.PRO_ON_SALE = False
    data = api_client.get("/api/v1/pro/").data
    assert (data["on_sale"], data["member"]) == (False, False)
    assert "snailog PRO" not in api_client.get("/terms/").content.decode()
    settings.PRO_ON_SALE = True
    assert "snailog PRO" in api_client.get("/terms/").content.decode()
    assert "RevenueCat" in api_client.get("/privacy/").content.decode()


def test_leaving_is_told_to_the_store(
    api_client: Any, me: Any, django_capture_on_commit_callbacks: Any
) -> None:
    Membership.objects.create(user=me, until=SOON, store="play_store")
    user_id = str(me.pk)
    with (
        patch("apps.users.api.v1.views.forget.delay") as delay,
        django_capture_on_commit_callbacks(execute=True),
    ):
        answer = api_client.post("/api/v1/users/me/delete/", {"password": "Sn4il-stamp-pw!"})
    assert answer.status_code == 204
    delay.assert_called_once_with(user_id)
