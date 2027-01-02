"""Live sessions in real time: who may open the socket, the watcher count, and what's sent."""

from typing import Any

import pytest
from allauth.account.models import EmailAddress
from asgiref.sync import async_to_sync, sync_to_async
from channels.testing.websocket import WebsocketCommunicator
from rest_framework.test import APIClient

from apps.live.models import LiveUpdate
from config.asgi import application
from tests.test_auth_flow import PASSWORD
from tests.test_feed import COLLECTION, call, client_for

LIVE = "/api/v1/live"
LOGIN = "/_allauth/app/v1/auth/login"


def token_for(client: APIClient) -> str:
    """A real JWT access token, as the app gets it by signing in."""
    user = client.user  # type: ignore[attr-defined]
    EmailAddress.objects.update_or_create(
        user=user, email=user.email, defaults={"verified": True, "primary": True}
    )
    response = APIClient().post(LOGIN, {"email": user.email, "password": PASSWORD}, format="json")
    assert response.status_code == 200, response.content
    return response.json()["meta"]["access_token"]


def ws(session_id: str, token: str | None) -> WebsocketCommunicator:
    query = f"?token={token}" if token else ""
    return WebsocketCommunicator(application, f"/ws/live/{session_id}/{query}")


async def refused(socket: WebsocketCommunicator) -> int:
    """The close code of a socket the server let in only to close it."""
    connected, _ = await socket.connect()
    assert connected
    message = await socket.receive_output()
    assert message["type"] == "websocket.close"
    return message["code"]


def run(scenario: Any) -> None:
    """One event loop for the whole scenario: sockets live in the loop that opened them."""
    async_to_sync(scenario)()


acall = sync_to_async(call)
atoken = sync_to_async(lambda client: token_for(client))


@pytest.fixture
def ana(transactional_db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(transactional_db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def start(client: APIClient, **extra: Any) -> dict[str, Any]:
    return call(
        client, "post", f"{LIVE}/", {"name": "Tuesday page", "visibility": "public", **extra}, 201
    )


def test_no_token_or_a_bad_one_is_turned_away(ana):
    session = start(ana)

    async def scenario() -> None:
        for token in (None, "not-a-token"):
            assert await refused(ws(session["id"], token)) == 4401

    run(scenario)


def test_watchers_are_counted_and_hear_every_change(ana, budi):
    session = start(ana)
    sid = session["id"]
    budi_token, ana_token = token_for(budi), token_for(ana)

    async def scenario() -> None:
        watcher = ws(sid, budi_token)
        assert (await watcher.connect())[0]
        assert await watcher.receive_json_from() == {"type": "watchers", "watchers": 1}
        assert (await acall(ana, "get", f"{LIVE}/{sid}/"))["watching"] == 1

        maker = ws(sid, ana_token)  # the maker isn't counted
        assert (await maker.connect())[0]
        assert await maker.receive_json_from() == {"type": "watchers", "watchers": 1}

        await acall(ana, "post", f"{LIVE}/{sid}/updates/", {"note": "base layer"}, 201)
        assert await watcher.receive_json_from() == {"type": "changed", "watchers": 1}
        await acall(ana, "patch", f"{LIVE}/{sid}/", {"status": "gluing washi"})
        assert (await watcher.receive_json_from())["type"] == "changed"

        await acall(ana, "post", f"{LIVE}/{sid}/finish/")
        assert await watcher.receive_json_from() == {"type": "ended", "watchers": 1}

        # The maker hears the same events, then the count dropping.
        assert [(await maker.receive_json_from())["type"] for _ in range(3)] == [
            "changed",
            "changed",
            "ended",
        ]
        await watcher.disconnect()
        assert await maker.receive_json_from() == {"type": "watchers", "watchers": 0}
        await maker.disconnect()

    run(scenario)


def test_a_private_session_opens_only_for_its_maker(ana, budi):
    session = start(ana, visibility="private")
    budi_token, ana_token = token_for(budi), token_for(ana)

    async def scenario() -> None:
        assert await refused(ws(session["id"], budi_token)) == 4404
        maker = ws(session["id"], ana_token)
        assert (await maker.connect())[0]
        await maker.disconnect()

    run(scenario)


def test_using_a_material_while_live_is_heard(ana, budi):
    pen = call(ana, "post", f"{COLLECTION}/items/", {"kind": "durable", "name": "Black pen"}, 201)
    session = start(ana)
    token = token_for(budi)

    async def scenario() -> None:
        watcher = ws(session["id"], token)
        await watcher.connect()
        await watcher.receive_json_from()
        usage = await acall(
            ana,
            "post",
            f"{COLLECTION}/usages/",
            {"creation": session["creation_id"], "material": pen["id"]},
            201,
        )
        assert (await watcher.receive_json_from())["type"] == "changed"
        await acall(ana, "post", f"{COLLECTION}/usages/{usage['id']}/reverse/", {}, 200)
        assert (await watcher.receive_json_from())["type"] == "changed"
        await watcher.disconnect()

    run(scenario)


def test_the_maker_can_take_a_moment_back(ana, budi):
    session = start(ana)
    url = f"{LIVE}/{session['id']}/updates/"
    call(ana, "post", url, {"note": "oops"}, 201)
    update_id = str(LiveUpdate.objects.get().pk)
    token = token_for(budi)

    async def scenario() -> None:
        watcher = ws(session["id"], token)
        await watcher.connect()
        await watcher.receive_json_from()
        await acall(budi, "delete", f"{url}{update_id}/", status=403)  # only the maker
        await acall(ana, "delete", f"{url}{update_id}/", status=204)
        assert (await acall(ana, "get", f"{LIVE}/{session['id']}/"))["timeline"] == []
        assert (await watcher.receive_json_from())["type"] == "changed"
        await acall(ana, "delete", f"{url}{update_id}/", status=404)
        await watcher.disconnect()

    run(scenario)


def test_who_is_taken_off_hears_nothing_more(ana, budi):
    """A session for chosen people: taken off while watching, the connection closes at once."""
    session = start(ana, visibility="selected", guests=["budi"])
    sid = session["id"]
    budi_token, ana_token = token_for(budi), token_for(ana)

    async def scenario() -> None:
        watcher, maker = ws(sid, budi_token), ws(sid, ana_token)
        assert (await watcher.connect())[0]
        await watcher.receive_json_from()
        assert (await maker.connect())[0]
        await maker.receive_json_from()

        people = f"/api/v1/people/guests/{session['creation_id']}/"
        await acall(ana, "patch", people, {"take_off": ["budi"]})
        closed = await watcher.receive_output()
        assert closed["type"] == "websocket.close"
        assert closed["code"] == 4404
        await watcher.disconnect()  # as the server does once it's closed
        heard = [await maker.receive_json_from() for _ in range(2)]
        assert {"type": "watchers", "watchers": 0} in heard
        await acall(ana, "post", f"{LIVE}/{sid}/updates/", {"note": "only us now"}, 201)
        assert (await maker.receive_json_from())["type"] == "changed"
        await maker.disconnect()

    run(scenario)


def test_making_it_private_closes_it_for_who_watches(ana, budi):
    session = start(ana)
    sid = session["id"]
    budi_token = token_for(budi)

    async def scenario() -> None:
        watcher = ws(sid, budi_token)
        assert (await watcher.connect())[0]
        await watcher.receive_json_from()
        await acall(ana, "patch", f"{LIVE}/{sid}/", {"visibility": "private"})
        while (closed := await watcher.receive_output())["type"] != "websocket.close":
            pass
        assert closed["code"] == 4404

    run(scenario)


def test_only_the_maker_hears_who_asks(ana, budi):
    session = start(ana, visibility="selected", guests=["budi"])
    sid = session["id"]
    dewi = client_for("dewi@example.com", "dewi", name="Dewi")
    budi_token, ana_token = token_for(budi), token_for(ana)

    async def scenario() -> None:
        watcher, maker = ws(sid, budi_token), ws(sid, ana_token)
        assert (await watcher.connect())[0]
        await watcher.receive_json_from()
        assert (await maker.connect())[0]
        await maker.receive_json_from()
        await acall(dewi, "post", f"/api/v1/people/door/{sid}/")
        assert (await maker.receive_json_from())["type"] == "asked"
        assert await watcher.receive_nothing()
        await maker.disconnect()
        await watcher.disconnect()

    run(scenario)
