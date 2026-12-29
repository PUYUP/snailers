"""Stickers people put on creations, and send over a live stage."""

from typing import Any

import pytest

from apps.feed.models import Sticker
from tests.test_feed import FEED, call, client_for, creation
from tests.test_live import LIVE, start
from tests.test_live_realtime import acall, run, token_for, ws

NOTIFICATIONS = "/api/v1/notifications/"


@pytest.fixture
def people(db):
    return [
        client_for(f"{name}@example.com", name, name=name.title())
        for name in ("ana", "budi", "cici")
    ]


@pytest.mark.django_db
def test_stickers_add_up_and_come_off(people):
    ana, budi, cici = people
    url = f"{FEED}/{creation(ana, 'Page')['id']}"
    call(budi, "post", f"{url}/stickers/so_cozy/")
    call(budi, "post", f"{url}/stickers/so_cozy/")  # once each
    call(budi, "post", f"{url}/stickers/teach_me/")
    answer = call(cici, "post", f"{url}/stickers/so_cozy/")
    assert answer["stickers"] == [
        {"sticker": "so_cozy", "count": 2, "mine": True},
        {"sticker": "teach_me", "count": 1, "mine": False},
    ]
    card = call(ana, "get", f"{FEED}/")["results"][0]
    assert [s["count"] for s in card["stickers"]] == [2, 1]
    call(cici, "post", f"{url}/stickers/rude/", status=404)

    # One notification each, with the latest words, gone again with the last sticker.
    def told() -> list[str]:
        return [n["text"] for n in call(ana, "get", NOTIFICATIONS)["results"]]

    assert told() == ["Cici stuck “So cozy!” on “Page”", "Budi stuck “Teach me!” on “Page”"]
    call(cici, "delete", f"{url}/stickers/so_cozy/", status=204)
    assert told() == ["Budi stuck “Teach me!” on “Page”"]
    call(ana, "post", f"{url}/stickers/so_neat/")  # on my own: no news to me
    assert len(told()) == 1


@pytest.mark.django_db
def test_nothing_sticks_on_a_private_creation(people):
    ana, budi, _ = people
    item = creation(ana, "Diary", visibility="private")
    call(budi, "post", f"{FEED}/{item['id']}/stickers/so_cozy/", status=404)


@pytest.mark.django_db(transaction=True)
def test_a_live_sticker_flies_past_everyone_and_stays_on_the_creation(people):
    ana, budi, _ = people
    session = start(ana)
    url = f"{LIVE}/{session['id']}/stickers/"
    ana_token = token_for(ana)

    async def scenario() -> None:
        maker = ws(session["id"], ana_token)
        assert (await maker.connect())[0]
        await maker.receive_json_from()
        for _ in range(2):  # as often as they like
            await acall(budi, "post", url, {"sticker": "so_neat"}, 204)
            message: dict[str, Any] = await maker.receive_json_from()
            assert (message["type"], message["sticker"]) == ("sticker", "so_neat")
        await maker.disconnect()

    run(scenario)
    assert Sticker.objects.count() == 1
    call(ana, "post", url, {"sticker": "so_neat"}, 400)  # not to myself
    call(budi, "post", url, {"sticker": "rude"}, 400)
    assert call(ana, "get", NOTIFICATIONS)["results"] == []
    call(ana, "post", f"{LIVE}/{session['id']}/finish/")
    call(budi, "post", url, {"sticker": "so_neat"}, 400)
    assert call(budi, "get", f"{FEED}/")["results"][0]["stickers"][0]["count"] == 1
