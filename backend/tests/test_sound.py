"""Two phones of one person: the room they meet in, and how a recording gets across."""

import base64
import datetime as dt
import uuid
from typing import Any

import pytest
from asgiref.sync import sync_to_async
from channels.testing.websocket import WebsocketCommunicator
from django.core.files.storage import default_storage
from django.test import Client
from django.utils import timezone
from rest_framework.test import APIClient

from apps.notifications import push
from apps.notifications.models import Device
from apps.sound import handovers, room
from apps.sound.models import Handover
from config.asgi import application
from tests.test_feed import call, client_for
from tests.test_live_realtime import acall, atoken, refused, run

SOUND = "/api/v1/sound"
M4A = b"\x00\x00\x00\x18ftypM4A \x00\x00\x00\x00M4A mp42" + b"\x07" * 400


@pytest.fixture
def ana(transactional_db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(transactional_db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


# --------------------------------------------------------------------------- the room ----


def ws(token: str | None, device: str | None) -> WebsocketCommunicator:
    return WebsocketCommunicator(application, f"/ws/sound/?token={token or ''}&device={device}")


def test_only_who_is_signed_in_and_says_which_phone_it_is(ana):
    async def scenario() -> None:
        assert await refused(ws("nonsense", str(uuid.uuid4()))) == 4401
        assert await refused(ws(await atoken(ana), "mine")) == 4400

    run(scenario)


def test_the_second_phone_is_asked_and_both_hear_each_other(ana, budi):
    async def scenario() -> None:
        one, two, room_id = str(uuid.uuid4()), str(uuid.uuid4()), str(uuid.uuid4())
        assert await acall(ana, "get", f"{SOUND}/room/") == {"rooms": []}
        token = await atoken(ana)
        main, second = ws(token, one), ws(token, two)
        other = ws(await atoken(budi), str(uuid.uuid4()))
        for socket in (main, second, other):
            await socket.connect()
            assert await socket.receive_json_from() == {"type": "room", "room": None}

        await main.send_json_to(
            {"type": "open", "room": {"id": room_id, "title": "Tuesday", "ahead": -40}}
        )
        opened = {"id": room_id, "device": one, "title": "Tuesday", "ahead": -40}
        assert await second.receive_json_from() == {"type": "room", "room": opened}
        assert await acall(ana, "get", f"{SOUND}/room/") == {"rooms": [opened]}
        assert await acall(budi, "get", f"{SOUND}/room/") == {"rooms": []}

        await second.send_json_to({"type": "clock", "sent": 5})
        answer = await second.receive_json_from()
        assert (answer["type"], answer["sent"]) == ("clock", 5)
        assert abs(answer["now"] - timezone.now().timestamp() * 1000) < 5000

        await second.send_json_to({"type": "say", "say": {"battery": 82}})
        assert await main.receive_json_from() == {
            "type": "said",
            "from": two,
            "say": {"battery": 82},
        }
        # What makes no sense is left alone.
        await second.send_to(text_data="{")
        await second.send_to(text_data="[1]")
        await second.send_json_to({"type": "open", "room": {"id": 4}})
        await second.send_json_to({"type": "say", "say": {"long": "x" * 5000}})
        await second.disconnect()
        assert await main.receive_json_from() == {"type": "left", "from": two}

        # Closing one that isn't open any more does nothing to the one that is.
        await main.send_json_to({"type": "close", "room": str(uuid.uuid4())})
        await main.send_json_to({"type": "clock", "sent": 1})
        await main.receive_json_from()
        assert (await acall(ana, "get", f"{SOUND}/room/"))["rooms"] == [opened]
        await main.send_json_to({"type": "close", "room": room_id})
        await main.send_json_to({"type": "clock", "sent": 2})
        await main.receive_json_from()
        assert await acall(ana, "get", f"{SOUND}/room/") == {"rooms": []}
        assert await other.receive_nothing()
        await main.disconnect()
        await other.disconnect()

    run(scenario)


def test_what_the_main_phone_wants_is_heard_later_as_well(ana):
    async def scenario() -> None:
        room_id, two = str(uuid.uuid4()), str(uuid.uuid4())
        token = await atoken(ana)
        main, second = ws(token, str(uuid.uuid4())), ws(token, two)
        for socket in (main, second):
            await socket.connect()
            await socket.receive_json_from()
        for what in ("pause", "nonsense", "stop"):
            await main.send_json_to({"type": "want", "room": room_id, "want": what})
        for what in ("pause", "stop"):
            told = {"type": "want", "room": room_id, "want": what}
            assert await second.receive_json_from() == told
        await second.disconnect()

        back = ws(token, f"{two}&room={room_id}")
        await back.connect()
        assert await back.receive_json_from() == {"type": "room", "room": None}
        assert await back.receive_json_from() == {"type": "want", "room": room_id, "want": "stop"}
        await main.disconnect()
        await back.disconnect()

    run(scenario)


def test_the_other_phones_are_asked_once(ana, monkeypatch):
    user = ana.user  # type: ignore[attr-defined]
    for name, language in (("main", "en"), ("old one", "id")):
        Device.objects.create(user=user, token=name, platform="android", language=language)
    sent: list[tuple[str, dict[str, Any]]] = []
    monkeypatch.setattr(push, "is_configured", lambda: True)
    monkeypatch.setattr(push, "send", lambda token, **message: sent.append((token, message)))

    async def scenario() -> None:
        main = ws(await atoken(ana), str(uuid.uuid4()))
        await main.connect()
        await main.receive_json_from()
        opened = {"id": str(uuid.uuid4()), "title": "Tuesday", "push": "main"}
        for _still_there in range(3):
            await main.send_json_to({"type": "open", "room": opened})
        await main.send_json_to({"type": "clock", "sent": 1})
        await main.receive_json_from()
        await main.disconnect()

    run(scenario)
    ((phone, message),) = sent
    assert phone == "old one"
    assert message["title"] == "Jadikan HP ini mikrofon?"
    assert message["body"].startswith("Tuesday: Kamu sedang menjurnal")
    assert message["data"]["type"] == "microphone"


def test_a_phone_that_never_stops_talking_isnt_listened_to(ana):
    async def scenario() -> None:
        token = await atoken(ana)
        main, second = ws(token, str(uuid.uuid4())), ws(token, str(uuid.uuid4()))
        for socket in (main, second):
            await socket.connect()
            await socket.receive_json_from()
        for i in range(200):
            await second.send_json_to({"type": "say", "say": {"n": i}})
        heard = 0
        while not await main.receive_nothing(timeout=0.2):
            await main.receive_json_from()
            heard += 1
        assert 40 <= heard < 120
        await main.disconnect()
        await second.disconnect()

    run(scenario)


# ------------------------------------------------------------------- a recording across ----


def put(address: str, body: bytes = M4A) -> int:
    path = "/" + address.split("/", 3)[3]
    return Client().put(path, body, content_type="audio/mp4").status_code


def hand_over(client: APIClient, room_id: str, body: bytes = M4A, **more: Any) -> str:
    key = str(uuid.uuid4())
    sent = call(client, "post", f"{SOUND}/handovers/", {"id": key, "size": len(M4A)}, 201)
    assert put(sent["url"], body) == 200
    call(client, "post", f"{SOUND}/handovers/kept/", kept(sent["token"], room_id, **more), 204)
    return key


def kept(token: str, room_id: str, **more: Any) -> dict[str, Any]:
    levels = base64.b64encode(b"\x01\x80\xff").decode()
    about = {"token": token, "room": room_id, "began": 1_000, "ms": 1_500, "total": 2}
    return {**about, "levels": levels, **more}


def test_a_recording_gets_to_the_other_phone_and_nothing_of_it_stays(
    ana, budi, django_capture_on_commit_callbacks
):
    room_id = str(uuid.uuid4())
    late = hand_over(ana, room_id, began=9_000)
    first = hand_over(ana, room_id)
    hand_over(ana, str(uuid.uuid4()))  # of another time

    waiting = call(ana, "get", f"{SOUND}/handovers/?rooms={room_id}")
    assert [one["id"] for one in waiting["handovers"]] == [first, late]
    assert not waiting["more"]
    got = waiting["handovers"][0]
    assert (got["began"], got["ms"], got["size"]) == (1_000, 1_500, len(M4A))
    assert base64.b64decode(got["levels"]) == b"\x01\x80\xff"
    answer = Client().get("/" + got["url"].split("/", 3)[3])
    assert b"".join(answer.streaming_content) == M4A

    assert call(budi, "get", f"{SOUND}/handovers/?rooms={room_id}")["handovers"] == []
    call(budi, "get", f"{SOUND}/handovers/{first}/", status=404)
    call(budi, "delete", f"{SOUND}/handovers/{first}/", status=204)
    assert call(ana, "get", f"{SOUND}/handovers/{first}/")["taken"] is False

    file = Handover.objects.get(pk=first).file.name
    for _again in range(2):
        with django_capture_on_commit_callbacks(execute=True):
            call(ana, "delete", f"{SOUND}/handovers/{first}/", status=204)
    assert not default_storage.exists(file)
    now = call(ana, "get", f"{SOUND}/handovers/{first}/")
    assert (now["taken"], now["url"], now["levels"]) == (True, None, "")
    waiting = call(ana, "get", f"{SOUND}/handovers/?rooms={room_id}")
    assert [one["id"] for one in waiting["handovers"]] == [late]


def test_sent_twice_it_is_there_once(ana):
    room_id, key = str(uuid.uuid4()), str(uuid.uuid4())
    start = {"id": key, "size": len(M4A)}
    sent = call(ana, "post", f"{SOUND}/handovers/", start, 201)
    put(sent["url"])
    for _again in range(2):
        call(ana, "post", f"{SOUND}/handovers/kept/", kept(sent["token"], room_id), 204)
    assert call(ana, "post", f"{SOUND}/handovers/", start, 201) == {"url": None, "token": None}
    assert Handover.objects.count() == 1


def test_what_cant_be_handed_over(ana, budi, monkeypatch):
    room_id, there = str(uuid.uuid4()), f"{SOUND}/handovers/"

    def begin(client: APIClient) -> dict[str, Any]:
        return call(client, "post", there, {"id": str(uuid.uuid4()), "size": len(M4A)}, 201)

    sent = begin(ana)
    call(ana, "post", f"{there}kept/", kept(sent["token"], room_id), 400)  # it never arrived
    assert put(sent["url"], M4A + b"more") == 403
    assert put(sent["url"], b"\x00" * len(M4A)) == 200
    call(ana, "post", f"{there}kept/", kept(sent["token"], room_id), 400)  # that isn't sound
    sent = begin(ana)
    put(sent["url"])
    call(budi, "post", f"{there}kept/", kept(sent["token"], room_id), 400)
    call(ana, "post", f"{there}kept/", kept(sent["token"], room_id, levels="?"), 400)
    call(ana, "post", there, {"id": str(uuid.uuid4()), "size": handovers.MAX_BYTES + 1}, 400)
    call(ana, "get", f"{there}?rooms=mine", status=400)
    call(ana, "post", f"{there}kept/", kept(sent["token"], room_id), 204)
    monkeypatch.setattr(handovers, "MOST_WAITING", len(M4A) + 10)
    call(ana, "post", there, {"id": str(uuid.uuid4()), "size": len(M4A)}, 400)


def test_the_main_phone_hears_that_it_can_be_fetched(ana):
    async def scenario() -> None:
        main = ws(await atoken(ana), str(uuid.uuid4()))
        await main.connect()
        await main.receive_json_from()
        room_id = str(uuid.uuid4())
        key = await sync_to_async(hand_over)(ana, room_id)
        assert await main.receive_json_from() == {"type": "handed", "room": room_id}
        await acall(ana, "delete", f"{SOUND}/handovers/{key}/", status=204)
        assert await main.receive_json_from() == {"type": "taken", "id": key}
        await main.disconnect()

    run(scenario)


def test_what_nobody_comes_for_is_thrown_away(ana):
    old, taken, new = (hand_over(ana, str(uuid.uuid4())) for _ in range(3))
    call(ana, "delete", f"{SOUND}/handovers/{taken}/", status=204)
    file = Handover.objects.get(pk=old).file.name
    at = timezone.now() - handovers.WAITS - dt.timedelta(hours=1)
    Handover.objects.filter(pk__in=[old, taken]).update(created_at=at)
    assert handovers.forget() == 1
    assert not default_storage.exists(file)
    call(ana, "get", f"{SOUND}/handovers/{old}/", status=404)
    assert call(ana, "get", f"{SOUND}/handovers/{taken}/")["taken"] is True
    assert call(ana, "get", f"{SOUND}/handovers/{new}/")["taken"] is False
    Handover.objects.update(created_at=at - handovers.REMEMBERED)
    assert handovers.forget() == 2


def test_the_files_go_with_the_account(ana):
    hand_over(ana, str(uuid.uuid4()))
    file = Handover.objects.get().file.name
    assert default_storage.exists(file)
    from tests.test_auth_flow import PASSWORD

    call(ana, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not Handover.objects.exists()
    assert not default_storage.exists(file)


def test_a_room_of_a_phone_that_went_silent_closes(ana):
    user = ana.user  # type: ignore[attr-defined]
    room.keep(user.pk, {"id": str(uuid.uuid4()), "device": str(uuid.uuid4())})
    assert room.current(user.pk)
    assert 60 < room.STAYS < 300
