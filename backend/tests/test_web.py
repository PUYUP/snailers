"""The pages behind a link, which look like the app: a profile, and a page of a journal."""

import datetime as dt
import os
import re
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest
from django.conf import settings
from django.utils import timezone, translation
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.collection.views import _bought
from apps.journal import drawn
from apps.journal.models import Made
from apps.users.models import User
from tests.test_feed import FEED, call, client_for, creation
from tests.test_journal import SHOWN_AS, bring_page
from tests.test_journal import show as show_page
from tests.test_made import add, show

pytestmark = pytest.mark.django_db
PINK, BLUE = 0xFFF2937E, 0xFF3355AA


def washi(client: APIClient, key: str, **more: Any) -> None:
    look = {"color": 0xFFF5E6C8, "pictures": [], "size": 0.8, "gap": 0.15, "lay": "straight"}
    add(client, "washi", key, **{**look, **more})
    show(client, "washi", key)


@pytest.fixture
def ana(settings: Any) -> APIClient:
    settings.SITE_URL = "https://snailog.test"
    client = client_for("ana@example.com", "ana", name="Ana")
    call(client, "patch", "/api/v1/users/me/profile/", {"web_page": True, "bio": "Slow pages"})
    return client


def page(query: str = "") -> str:
    answer = APIClient().get(f"/u/journal/ana/{query}")
    assert answer.status_code == 200
    html = answer.content.decode()
    if where := os.environ.get("SHOTS"):  # to look at
        name = re.sub(r"\W+", "-", query) or "first"
        Path(where, f"web{name}.html").write_text(html.replace("https://snailog.test", "."))
    return html


def tabs(html: str) -> dict[str, int]:
    found = re.findall(r'<a href="\?show=(\w+)"[^>]*>[^<]*<small>(\d+)', html)
    return {name: int(count) for name, count in found}


def test_the_tabs_of_the_app(ana: APIClient) -> None:
    assert "Nothing shared yet" in page()
    show_page(ana, public=True, words="At the sea")
    bring_page(ana)
    creation(ana, "On paper", pack="christmas")
    client_for("budi@example.com", "budi").post(f"{FEED}/authors/ana/follow/")
    html = page()
    assert tabs(html) == {"paper": 1, "digital": 1}
    assert "On paper" in html
    assert "looks/tape-christmas.png" in html
    assert "At the sea" not in html
    assert "1 follower" in html
    html = page("?show=digital")
    assert "At the sea" in html
    assert "On paper" not in html
    assert "On paper" in page("?show=nothing&page=x")


def test_what_someone_made(ana: APIClient) -> None:
    washi(ana, "own_1", print={"weave": "checks", "colors": [PINK, BLUE], "rows": 3})
    washi(ana, "own_2", pictures=["cafe/0", "shape/heart/ffd9574a"], lay="zigzag")
    for weave in ("gingham", "grid", "stripes", "lines", "slanted", "dots", "triangles"):
        print_ = {"weave": weave, "colors": [PINK, BLUE], "rows": 3}
        washi(ana, f"own_{weave}", print=print_)
    spots = [{"picture": "shape/star/ff3355aa", "x": 1, "y": 0.1, "size": 0.9, "turn": 0.4}]
    washi(ana, "own_3", spots=spots)
    html = page("?show=handmade")
    assert tabs(html) == {"handmade": 10}
    assert html.count('aria-label="Washi"') == 10
    assert "sticker-cafe-0.png" in html
    assert "#f2937e" in html
    assert 'class="made long"' in page("?show=handmade&kind=washi")
    Made.objects.update(taken_down_at=timezone.now())
    assert tabs(page()) == {}


def test_washi_that_makes_no_sense_is_plain() -> None:
    plain = {"color": PINK, "pictures": [], "size": 1, "gap": 0, "lay": "straight"}
    for wrong in (
        {"print": {"weave": "checks", "colors": ["red"]}},
        {"print": {"weave": "checks", "colors": [PINK], "rows": "many"}},
        {"print": [1], "spots": [{"picture": "a"}]},
        {"pictures": ["a"], "size": float("nan")},
        {"pictures": ['"><script>'], "size": 0},
    ):
        svg = drawn.washi({**plain, **wrong}, {}, "/looks", 60)
        assert svg.count("<path") == 1
        assert "script" not in svg
    svg = drawn.washi({**plain, "pictures": ["cat"]}, {"cat": 'x"y&z'}, "/looks", 60)
    assert 'href="x&quot;y&amp;z"' in svg


def test_hundreds_are_seen_page_by_page(ana: APIClient) -> None:
    owner = User.objects.get(email="ana@example.com")
    Item.objects.bulk_create(
        Item(
            owner=owner,
            module="journaling",
            kind="creation",
            name=f"Page {number:03}",
            visibility="public",
            published_at=timezone.now(),
        )
        for number in range(200)
    )
    html = page()
    assert html.count("<article") == 12
    assert "1 of 17" in html
    seen = re.findall(r"Page \d{3}(?=</a></h2>)", html)
    while more := re.search(r'href="(\?[^"]+)">Older', html):
        html = page(more[1].replace("&amp;", "&"))
        seen += re.findall(r"Page \d{3}(?=</a></h2>)", html)
    assert len(seen) == len(set(seen)) == 200


def test_queries_dont_grow(ana: APIClient, django_assert_max_num_queries: Any) -> None:
    for number in range(8):
        creation(ana, f"Page {number}")
    with django_assert_max_num_queries(25):
        page()


def test_what_a_page_was_made_with(ana: APIClient) -> None:
    rows = [
        {"kind": "washi", "id": "cafe/0", "amount": 124.0},
        {"kind": "sticker", "id": "mine", "amount": 2},
        {"kind": "pen", "id": "brush"},
    ]
    show_page(ana, public=True, used=[rows])
    bring_page(ana)
    html = APIClient().get(f"/s/{SHOWN_AS}/").content.decode()
    for word in ("What was used", "Café", "12.4 cm", "Handmade", "2×", "Brush"):  # noqa: RUF001
        assert word in html


def test_in_the_language_of_the_browser(ana: APIClient) -> None:
    rows = [{"kind": "washi", "id": "cafe/0", "amount": 124.0}, {"kind": "pen", "id": "brush"}]
    show_page(ana, public=True, used=[rows])
    bring_page(ana)
    creation(ana, "On paper")
    Item.objects.filter(name="On paper").update(published_at="2026-03-05T10:00Z")

    def see(path: str, language: str) -> str:
        answer = APIClient().get(path, headers={"Accept-Language": language})
        assert answer.status_code == 200
        assert "Accept-Language" in answer["Vary"]
        return answer.content.decode()

    html = see("/u/journal/ana/", "id-ID,id;q=0.9,en;q=0.8")
    for word in ('<html lang="id">', "Jurnal fisik", "0 pengikut", "Ikuti", "Maret 2026"):
        assert word in html
    assert "Paper journal" not in html
    html = see(f"/s/{SHOWN_AS}/", "id")
    for word in ("Yang dipakai", "Kafe", "12,4 cm", "Kuas", "Lihat di snailog"):
        assert word in html
    assert "2026年3月5日" in see("/u/journal/ana/", "ja")
    for code, _name in settings.LANGUAGES:
        for path in ("/u/journal/ana/", "/u/journal/ana/?show=digital", f"/s/{SHOWN_AS}/"):
            html = see(path, code)
            assert f'<html lang="{code}">' in html
            assert "%(" not in html
    # What we don't speak is English.
    assert "Paper journal" in see("/u/journal/ana/", "nl")


def test_a_purchase_as_each_language_writes_it() -> None:
    lot = {"units": 3, "unit_price": Decimal("15000.00"), "currency": "IDR"}
    lot["acquired_on"] = dt.date(2026, 12, 5)
    said = {}
    for code in ("en", "id", "de"):
        with translation.override(code):
            one = _bought(lot, "sheet")
            said[code] = (one["amount"], one["price"], one["day"])
    assert said == {
        "en": ("3 sheets", "IDR 15,000", "5 Dec 2026"),
        "id": ("3 lembar", "IDR 15.000", "5 Des. 2026"),
        "de": ("3 Bogen", "IDR 15.000", "5. Dezember 2026"),
    }
