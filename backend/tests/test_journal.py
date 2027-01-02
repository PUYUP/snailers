"""The digital journal: what the app sends comes back the same, wherever it's asked for."""

import base64
import datetime as dt
import gzip
import io
import json
import math
from typing import Any

import pytest
from django.core.files.storage import default_storage
from django.utils import timezone
from PIL import Image, PngImagePlugin
from rest_framework.test import APIClient

from apps.collection.models import Item
from apps.journal import recordings
from apps.journal.models import (
    Book,
    BoxIcon,
    Habit,
    HabitDay,
    HabitIcon,
    Label,
    Lettering,
    Mood,
    MoodIcon,
    Page,
    Penned,
    Picture,
    PlanEntry,
    Post,
    Recall,
    Recording,
    RollUse,
    Shelf,
    Stroke,
    Thing,
)
from apps.journal.services import empty_bins, erase_owner_journal
from apps.users.models import User
from tests.device import jpeg, put
from tests.test_feed import call, client_for, creation

pytestmark = pytest.mark.django_db

JOURNAL = "/api/v1/journal"
OF_A_PLANNER = (
    "entry",
    "routine",
    "habit",
    "habitday",
    "mood",
    "moodicon",
    "habiticon",
    "boxicon",
)
PLANNED = ("planner", *OF_A_PLANNER)

HAND = {
    "rows": [
        [
            {"nib": "pen", "color": 0xFF27408B, "points": [30, 120, 4, -9, 12, 0], "press": "456"},
            {"nib": "marker", "size": 0.7, "points": [200, 140]},
        ],
        [],
        [{"nib": "pencil", "points": [0, 100, -3, 8]}],
    ]
}


def _line(*points: float) -> dict[str, Any]:
    return {"nib": "pen", "points": points or (1, 2)}


ENTITIES: dict[str, dict[str, Any]] = {
    "sticker": {"ratio": 1.25},
    "stamp": {},
    "washi": {
        "color": 0xFFAA8855,
        "pictures": ["s1", "s2"],
        "size": 9.5,
        "gap": 2.0,
        "lay": "up",
        "spots": [{"picture": "s1", "x": 0.4, "y": -0.5, "size": 1.3, "turn": 0.4}],
    },
    "paper": {"average": 0xFFEEEEEE, "strength": 0.6},
    "layout": {"name": "Week", "width": 148.0, "height": 210.0, "things": [{"kind": "frame"}]},
    "palette": {"colors": [0xFF112233, 0x80FFFFFF]},
    "tags": {"words": ["musim hujan", "kopi"]},
    "roll": {"used": 812.5},
    "label": {
        "name": "Pasar malam",
        "day": "2026-12-28",
        "tab": "red",
        "word": "Penting",
        "answers": "p0",
    },
    "recall": {
        "page": "p1",
        "day": "2028-01-02",
        "at": 1140,
        "things": ["t1", "t2"],
        "yearly": True,
        "words": "Masih suka minggu yang pelan begini, nggak?",
        "since": "2027-01-02",
        "seen": "2028-01-02",
    },
    "planner": {
        "each": "day",
        "title": "Caveat",
        "text": "Patrick Hand",
        "color": 0xFF84492A,
        "soft": 0xFFF6DDB0,
        "paper": 0xFFFFFDF7,
        "ruling": "dots",
        "tick": "heart",
        "round": False,
        "sections": ["plan", "tasks"],
        "hours": [0, 480, 1410],
        "gathers": ["b2", "b3"],
        "names": {"task": "To buy", "note": "Ide"},
        "penned": False,
    },
    "entry": {
        "planner": "b1",
        "day": "2027-01-06",
        "kind": "plan",
        "text": "jalan pagi",
        "place": 0,
        "begins": 360,
        "ends": 400,
        "remind": 0,
        "done": False,
        "routine": "routine_1",
        "skipped": False,
        "boxes": {"box": {"picture": "emoji/🛒"}, "tick": {"picture": "s1", "alone": True}},
        "hand": HAND,
    },
    "routine": {
        "planner": "b1",
        "kind": "task",
        "since": "2027-01-04",
        "until": "2027-06-30",
        "text": "siram tanaman",
        "place": 3,
        "begins": 0,
        "ends": 1440,
        "remind": 10,
        "weekdays": [1, 3, 7],
        "boxes": {"box": {"picture": "emoji/💊", "ratio": 1.2, "color": 0xFF84492A}},
        "hand": HAND,
    },
    "habit": {
        "planner": "b1",
        "name": "Minum air",
        "icon": "glass",
        "place": 0,
        "since": "2027-01-01",
        "until": "2027-02-01",
    },
    "penned": {"word": "Rabu", "hand": HAND},
    "habitday": {"planner": "b1", "habit": "habit_1", "day": "2027-01-06"},
    "mood": {"planner": "b1", "day": "2027-01-06", "mood": "happy"},
    "habiticon": {
        "habit": "habit_1",
        "picture": "s1",
        "ratio": 1.4,
        "color": 0xFF84492A,
        "chosen": 0xFF4E9F5B,
        "planner": "b1",
        "day": "2027-01-06",
    },
    "boxicon": {
        "part": "tick",
        "picture": "emoji/🌸",
        "ratio": 1.0,
        "color": 0xFF84492A,
        "chosen": 0xFF4E9F5B,
        "alone": True,
        "planner": "b1",
        "day": "2027-01-06",
    },
    "moodicon": {
        "mood": "awful",
        "picture": "emoji/😢",
        "ratio": 1.0,
        "color": 0xFF84492A,
        "chosen": 0xFFD9534A,
        "planner": "b1",
        "day": "2027-01-06",
    },
}
BOX: dict[str, Any] = {"pose": [10.0, 20.0, 0.5, 1.5], "size": [30.0, 40.0]}
THINGS: list[dict[str, Any]] = [
    {
        "id": "tape",
        "kind": "tape",
        "ends": ["straight", "ribbon"],
        "roll": "gingham",
        "width": 15.0,
        "line": [1.0, 2.0, 3.0, 4.0],
        "seed": 123456789012,
        "lock": True,
    },
    {
        "id": "sticker",
        "kind": "sticker",
        "picture": "s1",
        "print": False,
        "group": "g",
        "pale": True,
    }
    | BOX,
    {
        "id": "photo",
        "kind": "photo",
        "picture": "p1",
        "look": "polaroid",
        "part": [0.0, 0.1, 0.9, 1.0],
        "tilt": -0.12,
        "holes": [[[0.2, 0.2, 0.4, 0.2, 0.3, 0.4]], [[0.6, 0.6, 0.8, 0.6, 0.7, 0.8]]],
        "rims": ["torn", "plain"],
        **BOX,
    },
    {
        "id": "ink",
        "kind": "ink",
        **BOX,
        "strokes": [
            {"nib": "pen", "color": 0xFF000000, "size": 0.7, "seed": 5, "points": [0.0, 1.0]},
            {
                "nib": "stamp",
                "color": 0xFF0000FF,
                "print": "own_1",
                "points": [0.0, 1.0, 2.0, 3.0],
                "press": [0.5, 0.6],
                "tilt": 3,
            },
        ],
    },
    {
        "id": "frame",
        "kind": "frame",
        "form": "arch",
        "flow": "all",
        "line": 0xFF000000,
        "wide": 2.4,
        "fill": 0xFFFFFFFF,
        "blend": 0xFFFF0000,
        "lean": "down",
        "corner": 3.0,
        "square": 12,
        "drawn": [0.0, 0.0, 1.0, 1.0],
        **BOX,
    },
    {
        "id": "words",
        "kind": "words",
        "text": "Halo\n🐌",
        "fitted": False,
        "hand": HAND,
        "style": {
            "font": "Caveat",
            "letters": 6.0,
            "color": 0xFF332211,
            "bold": True,
            "italic": False,
            "align": "center",
            "edge": 0.4,
            "edgeColor": 0xFFFFFFFF,
            "shadow": "soft",
            "glow": 2,
            "solid": True,
        },
        **BOX,
    },
    {"id": "future", "kind": "hologram", "lock": True, "beams": [1, {"a": None}], "size": 3},
    {
        "id": "piece",
        "kind": "photo",
        "picture": "p1",
        "look": "plain",
        "part": [0.2, 0.2, 0.4, 0.4],
        "piece": [[0.2, 0.2, 0.4, 0.2, 0.3, 0.4], [0.28, 0.25, 0.32, 0.25, 0.3, 0.3]],
        "edge": "torn",
        **BOX,
    },
]


def keep(client: APIClient, *changes: dict[str, Any]) -> list[dict[str, Any]]:
    changes = tuple({"base": 0, **change} for change in changes)
    kept = call(client, "post", f"{JOURNAL}/changes/", {"changes": list(changes)})
    return kept["changes"]


def book(key: str = "b1", base: int = 0, pages: tuple[str, ...] = (), **data: Any) -> dict:
    look = {"name": "Harian", "size": "a5", "color": 0xFF885533, "pages": list(pages)}
    return {"kind": "book", "key": key, "base": base, "data": look | data}


def write(client: APIClient, key: str, things: Any, base: int = 0, **extra: Any) -> dict:
    body = {"base": base, "paper": {}, "order": [one["id"] for one in things], "things": things}
    return call(client, "put", f"{JOURNAL}/pages/{key}/", body | extra)


def changed(client: APIClient, after: int = 0) -> dict[str, Any]:
    return call(client, "get", f"{JOURNAL}/changes/?after={after}")


@pytest.fixture
def me() -> APIClient:
    return client_for("a@example.com", "a")


def test_needs_an_account() -> None:
    assert APIClient().get(f"{JOURNAL}/changes/").status_code == 401


def test_everything_comes_back(me: APIClient) -> None:
    kept = keep(
        me,
        book(
            pages=("p2", "p1"),
            pattern="dots",
            sticker="s1",
            scattered=True,
            named=False,
            photo="c1",
            source="c1_from",
            part=[0.0, 0.0, 1.0, 0.5],
            ribbon="red",
        ),
        *({"kind": kind, "key": f"{kind}_1", "data": data} for kind, data in ENTITIES.items()),
    )
    assert all(one["saved"] for one in kept)
    answer = changed(me)
    assert answer["revision"] == len(kept)
    assert not answer["more"]
    assert answer["changes"] == [
        {name: value for name, value in one.items() if name != "saved"} for one in kept
    ]
    told = {one["kind"]: one["data"] for one in answer["changes"]}
    assert {kind: told[kind] for kind in ENTITIES} == ENTITIES
    assert told["book"]["pages"] == ["p2", "p1"]
    assert told["book"]["ribbon"] == "red"
    assert told["book"]["named"] is False
    assert changed(me, answer["revision"])["changes"] == []


def test_a_page_in_its_parts(me: APIClient) -> None:
    keep(me, book(pages=("p1",)))
    paper = {"color": 0xFFFFF8E7, "ruling": "dots", "photo": "paper_1", "grain": 2}
    kept = write(me, "p1", THINGS, paper=paper)
    assert (kept["saved"], kept["missing"]) == (True, [])
    page = call(me, "get", f"{JOURNAL}/pages/p1/")
    assert page["things"] == THINGS
    assert page["paper"] == paper
    assert page["revision"] == kept["revision"]
    assert Thing.objects.get(key="tape").roll == "gingham"
    assert Lettering.objects.get().font == "Caveat"
    assert Stroke.objects.count() == 2
    header = changed(me)["changes"][-1]
    assert header["kind"] == "page"
    assert header["data"] == {}


def test_only_what_changed_is_sent(me: APIClient) -> None:
    keep(me, book(pages=("p1",)))
    first = write(me, "p1", THINGS)
    untouched = Thing.objects.get(key="photo").pk
    words = {**THINGS[5], "text": "Baru"}
    order = ["words", "photo", "ink"]
    kept = write(me, "p1", [words], base=first["revision"], order=order)
    assert kept["saved"]
    page = call(me, "get", f"{JOURNAL}/pages/p1/")
    assert page["things"] == [words, THINGS[2], THINGS[3]]
    assert Thing.objects.get(key="photo").pk == untouched
    assert Lettering.objects.count() == 1


def test_a_page_that_changed_meanwhile(me: APIClient) -> None:
    keep(me, book(pages=("p1",)))
    first = write(me, "p1", THINGS[:1])
    second = write(me, "p1", THINGS[:2], base=first["revision"])
    late = write(me, "p1", THINGS[2:3], base=first["revision"])
    assert not late["saved"]
    assert late["revision"] == second["revision"]
    assert Thing.objects.count() == 2


def test_things_that_never_came(me: APIClient) -> None:
    kept = write(me, "p1", THINGS[:1], order=["tape", "lost"])
    assert (kept["saved"], kept["missing"]) == (False, ["lost"])
    assert not Page.objects.exists()


def test_something_that_changed_meanwhile(me: APIClient) -> None:
    (first,) = keep(me, book())
    (second,) = keep(me, book(base=first["revision"], name="Dari tablet"))
    (late,) = keep(me, book(base=first["revision"], name="Dari HP"))
    assert not late["saved"]
    assert late["data"]["name"] == "Dari tablet"
    assert late["revision"] == second["revision"]


def test_what_is_left_out_is_gone(me: APIClient) -> None:
    (first,) = keep(me, book(photo="c1", part=[0.0, 0.0, 1.0, 1.0], named=True))
    (second,) = keep(me, book(base=first["revision"]))
    assert second["data"].keys() == {"name", "size", "color", "pages"}


def test_pages_in_their_order(me: APIClient) -> None:
    (first,) = keep(me, book(pages=("p1", "p2", "p3")))
    (second,) = keep(me, book(base=first["revision"], pages=("p3", "p1", "p2")))
    assert second["data"]["pages"] == ["p3", "p1", "p2"]


def test_tearing_out_a_page(me: APIClient) -> None:
    keep(me, book(pages=("p1", "p2")))
    kept = write(me, "p1", THINGS)
    (torn,) = keep(me, {"kind": "page", "key": "p1", "base": kept["revision"], "removed": True})
    assert (torn["saved"], torn["removed"]) == (True, True)
    assert not Thing.objects.exists()
    told = {(one["kind"], one["key"]): one for one in changed(me)["changes"]}
    assert told["page", "p1"]["removed"]
    assert told["book", "b1"]["data"]["pages"] == ["p2"]
    assert me.get(f"{JOURNAL}/pages/p1/").status_code == 404
    # Another device that hadn't heard yet: gone is gone.
    late = write(me, "p1", THINGS, base=kept["revision"])
    assert (late["saved"], late["removed"]) == (False, True)


def test_a_page_changed_before_it_was_torn_out_elsewhere(me: APIClient) -> None:
    first = write(me, "p1", THINGS[:1])
    write(me, "p1", THINGS[:2], base=first["revision"])
    (torn,) = keep(me, {"kind": "page", "key": "p1", "base": first["revision"], "removed": True})
    assert (torn["saved"], torn["removed"]) == (False, False)
    assert Thing.objects.count() == 2


def test_throwing_away_a_book(me: APIClient) -> None:
    (kept,) = keep(me, book(pages=("p1",)))
    write(me, "p1", THINGS)
    write(me, "front_b1", THINGS)
    assert Page.objects.get(key="front_b1").kind == Page.Kind.FRONT
    (gone,) = keep(me, {"kind": "book", "key": "b1", "base": kept["revision"], "removed": True})
    assert (gone["saved"], gone["removed"]) == (True, True)
    # Its cover goes with it. A page is only gone when that's said: it could be moving.
    page = Page.objects.get(key="p1")
    assert page.removed_at is None
    assert {thing.page for thing in Thing.objects.all()} == {page}
    keep(me, {"kind": "page", "key": "p1", "base": page.revision, "removed": True})
    assert not Thing.objects.exists()
    assert {one["key"] for one in changed(me)["changes"] if one["removed"]} == {
        "b1",
        "p1",
        "front_b1",
    }
    (again,) = keep(me, {"kind": "book", "key": "b1", "base": 0, "removed": True})
    assert again["saved"]


def test_a_page_goes_to_the_bin_and_back(me: APIClient) -> None:
    (first,) = keep(me, book(pages=("p1", "p2")))
    write(me, "p1", THINGS)
    thrown = {"thrown": 1_798_653_336_123, "from": "b1", "place": 0}
    label = {"kind": "label", "key": "p1", "data": {"name": "At the sea", "day": "2026-12-28"}}
    # The book it goes to comes first, so it's never in none.
    binned, left, named = keep(
        me,
        book("thrown_p1", pages=("p1",), **thrown),
        book(base=first["revision"], pages=("p2",)),
        label,
    )
    assert all(one["saved"] for one in (binned, left, named))
    told = {one["key"]: one["data"] for one in changed(me)["changes"] if one["kind"] == "book"}
    assert told["thrown_p1"] == {**book()["data"], **thrown, "pages": ["p1"]}
    assert told["b1"]["pages"] == ["p2"]
    assert named["data"] == label["data"]
    assert Page.objects.get(key="p1").things.count() == len(THINGS)

    # Back again; the journal it goes to is refused, and still nothing of the page is lost.
    refused, gone = keep(
        me,
        book(base=first["revision"], pages=("p1", "p2")),
        {
            "kind": "book",
            "key": "thrown_p1",
            "base": binned["revision"],
            "removed": True,
        },
    )
    assert (refused["saved"], gone["saved"]) == (False, True)
    assert Page.objects.get(key="p1").things.count() == len(THINGS)
    (back,) = keep(me, book(base=left["revision"], pages=("p1", "p2")))
    assert back["data"]["pages"] == ["p1", "p2"]
    assert "thrown" not in back["data"]


@pytest.mark.parametrize(
    "wrong", [{"thrown": -1}, {"thrown": "today"}, {"place": -1}, {"from": 3}, {"thrown": 1 << 50}]
)
def test_what_a_bin_does_not_take(me: APIClient, wrong: dict[str, Any]) -> None:
    changes = {"changes": [book(**wrong)]}
    assert me.post(f"{JOURNAL}/changes/", changes, format="json").status_code == 400


def test_a_label_has_a_day(me: APIClient) -> None:
    for wrong in ("soon", "2026-13-01", 5):
        change = {"kind": "label", "key": "p1", "data": {"day": wrong}}
        answer = me.post(f"{JOURNAL}/changes/", {"changes": [change]}, format="json")
        assert answer.status_code == 400


@pytest.mark.parametrize(
    "wrong",
    [
        {"day": "soon"},
        {"day": None},
        {"at": 1441},
        {"at": "19.00"},
        {"page": ""},
        {"things": "t1"},
        {"yearly": 1},
        {"words": "a" * 2001},
        {"since": "2027-02-30"},
    ],
)
def test_a_page_comes_back_on_a_day(me: APIClient, wrong: dict[str, Any]) -> None:
    change = {"kind": "recall", "key": "r1", "data": ENTITIES["recall"] | wrong}
    answer = me.post(f"{JOURNAL}/changes/", {"changes": [change]}, format="json")
    assert answer.status_code == 400


def test_a_page_torn_out_does_not_come_back(me: APIClient) -> None:
    def recall(key: str, page: str) -> dict[str, Any]:
        return {"kind": "recall", "key": key, "data": ENTITIES["recall"] | {"page": page}}

    keep(me, book(pages=("p1", "p2")), recall("r1", "p1"), recall("r2", "p2"), recall("r3", "p1"))
    write(me, "p1", THINGS)
    revision = write(me, "p2", THINGS)["revision"]
    keep(me, {"kind": "page", "key": "p2", "base": revision, "removed": True})
    here = Recall.objects.filter(removed_at=None)
    assert set(here.values_list("key", flat=True)) == {"r1", "r3"}
    assert "r2" in {one["key"] for one in changed(me)["changes"] if one["removed"]}


def test_the_bin_is_emptied_after_a_while(me: APIClient) -> None:
    def ago(days: int) -> int:
        return round((timezone.now() - dt.timedelta(days=days)).timestamp() * 1000)

    keep(
        me,
        book(pages=("p0",)),
        book("old", pages=("p1", "p2"), thrown=ago(31)),
        book("new", pages=("p3",), thrown=ago(29)),
        {"kind": "label", "key": "p1", "data": {"name": "Old"}},
    )
    for name in ("p0", "p1", "p2", "p3", "front_old"):
        write(me, name, THINGS)
    # By the date of a phone, which can be any: here it came just now.
    assert empty_bins() == 0
    Book.objects.update(updated_at=timezone.now() - dt.timedelta(days=31))
    assert empty_bins() == 1
    here = Page.objects.filter(removed_at=None)
    assert set(here.values_list("key", flat=True)) == {"p0", "p3"}
    assert set(Thing.objects.values_list("page__key", flat=True)) == {"p0", "p3"}
    gone = {one["key"] for one in changed(me)["changes"] if one["removed"]}
    assert gone == {"old", "p1", "p2", "front_old"}
    # As long as the strip on each of them.
    line = next(one["line"] for one in THINGS if one["kind"] == "tape")
    long = sum(
        math.dist(line[at : at + 2], line[at + 2 : at + 4]) for at in range(0, len(line) - 2, 2)
    )
    assert RollUse.objects.get().used == pytest.approx(3 * long)
    assert not Label.objects.filter(removed_at=None).exists()
    assert empty_bins() == 0


def test_the_pages_of_a_planner_have_a_day(me: APIClient) -> None:
    first, second, wrong = "plan_b1_20270106", "plan_b1_20270107", "plan_b1_20270231"
    keep(me, book(pages=(first, "p1", wrong)))
    write(me, second, THINGS)
    days = dict(Page.objects.values_list("key", "day"))
    assert days == {
        first: dt.date(2027, 1, 6),
        second: dt.date(2027, 1, 7),
        "p1": None,
        wrong: None,
    }
    # How its pages are set out isn't one of them, whichever comes first.
    write(me, "pattern_b1", THINGS)
    write(me, "pattern_b2", THINGS)
    (kept,) = keep(me, book("b2", pages=("p2",)))
    assert kept["data"]["pages"] == ["p2"]
    pattern = Page.objects.get(key="pattern_b2")
    assert (pattern.kind, pattern.book) == (Page.Kind.PATTERN, Book.objects.get(key="b2"))
    assert Page.objects.get(key="pattern_b1").book == Book.objects.get(key="b1")


def test_a_page_of_a_planner_can_be_for_more_than_a_day(me: APIClient) -> None:
    dot = {"nib": "rule", "color": 0xFF84492A, "points": [0, 0], "seed": 1}
    for name, each, first in (
        ("w1", "week", "20270104"),
        ("m1", "month", "20270101"),
        ("y1", "year", "20270101"),
    ):
        page = f"plan_{name}_{first}"
        keep(me, book(name, pages=(page,)))
        planner = ENTITIES["planner"] | {"each": each}
        (kept,) = keep(me, {"kind": "planner", "key": name, "data": planner})
        assert kept["data"]["each"] == each
        dots = {
            "id": "plan.dots.habit_0j5gq2k7wx9ab",
            "kind": "ink",
            "strokes": [dot, dot],
            "print": True,
            **BOX,
        }
        write(me, page, [dots])
        (there,) = call(me, "get", f"{JOURNAL}/pages/{page}/")["things"]
        assert [one["points"] for one in there["strokes"]] == [[0, 0], [0, 0]]
        assert Page.objects.get(key=page).day == dt.date.fromisoformat(first)


def test_a_page_knows_what_was_taken_off_it(me: APIClient) -> None:
    page = f"{JOURNAL}/pages/plan_b1_20270106/"
    paper = {"color": 0xFFFFFDF7, "gone": ["plan.bell.0600", "plan.under.2"]}
    kept = write(me, "plan_b1_20270106", THINGS, paper=paper)
    assert call(me, "get", page)["paper"] == paper
    kept = write(me, "plan_b1_20270106", THINGS, base=kept["revision"])
    assert call(me, "get", page)["paper"] == {}
    row = Page.objects.get()
    assert (row.gone, row.since, row.day) == (None, None, dt.date(2027, 1, 6))
    write(me, "pattern_b1", THINGS, paper={"since": "2027-01-06"})
    assert call(me, "get", f"{JOURNAL}/pages/pattern_b1/")["paper"] == {"since": "2027-01-06"}


def test_a_planner_goes_with_all_that_was_planned_in_it(me: APIClient) -> None:
    kept = keep(
        me,
        book(),
        book("b2"),
        *({"kind": kind, "key": f"{kind}_1", "data": ENTITIES[kind]} for kind in PLANNED),
        *(
            {"kind": kind, "key": "other", "data": ENTITIES[kind] | {"planner": "b2"}}
            for kind in OF_A_PLANNER
        ),
        {"kind": "planner", "key": "b1", "data": ENTITIES["planner"]},
        {"kind": "moodicon", "key": "happy", "data": {"mood": "happy", "picture": "line/star"}},
    )
    write(me, "pattern_b1", THINGS)
    seen = changed(me)["revision"]
    base = kept[0]["revision"]
    keep(me, {"kind": "book", "key": "b1", "base": base, "removed": True})
    gone = {(one["kind"], one["key"]) for one in changed(me, seen)["changes"]}
    assert gone == {
        ("book", "b1"),
        ("page", "pattern_b1"),
        ("planner", "b1"),
        *((kind, f"{kind}_1") for kind in OF_A_PLANNER),
    }
    # The phone says so as well: that's nothing new.
    (again,) = keep(me, {"kind": "entry", "key": "entry_1", "base": 0, "removed": True})
    assert (again["saved"], again["removed"]) == (True, True)
    for model in (PlanEntry, Habit, HabitDay, Mood):
        assert model.objects.get(removed_at=None).key == "other"


def test_habits_and_moods_from_before_every_planner_had_its_own(me: APIClient) -> None:
    old = {
        kind: {name: value for name, value in ENTITIES[kind].items() if name != "planner"}
        for kind in ("habit", "habitday", "mood")
    }
    keep(me, *({"kind": kind, "key": kind, "data": data} for kind, data in old.items()))
    seen = {one["kind"]: one["data"] for one in changed(me)["changes"]}
    assert seen == old  # and not an empty planner: the app sees they're still to be shared out


def test_the_washi_of_a_planner_comes_from_no_roll(me: APIClient) -> None:
    long_ago = timezone.now() - dt.timedelta(days=31)
    keep(me, book("old", pages=("p1",), thrown=round(long_ago.timestamp() * 1000)))
    write(me, "p1", [THINGS[0] | {"id": "plan.washi"}])
    Book.objects.update(updated_at=long_ago)
    assert empty_bins() == 1
    assert not RollUse.objects.exists()


def test_the_front_is_no_page_of_the_book(me: APIClient) -> None:
    write(me, "front_b1", THINGS[:1])  # may come before its book
    (kept,) = keep(me, book(pages=("p1",)))
    assert kept["data"]["pages"] == ["p1"]
    assert Page.objects.get(key="front_b1").book == Book.objects.get()


def test_in_parts(me: APIClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("apps.journal.api.v1.views.MOST", 2)
    keep(me, *({"kind": "stamp", "key": f"s{at}", "data": {}} for at in range(5)))
    seen, after, more = [], 0, True
    while more:
        answer = changed(me, after)
        seen += [one["key"] for one in answer["changes"]]
        after, more = answer["revision"], answer["more"]
    assert seen == ["s0", "s1", "s2", "s3", "s4"]
    assert after == 5


@pytest.mark.parametrize(
    "thing",
    [
        {"id": "", "kind": "ink"},
        {"id": "a", "kind": "tape", "roll": "x", "width": "wide", "line": [1, 2]},
        {"id": "a", "kind": "tape", "roll": "x", "width": 3, "line": [1, 2, 3]},
        {"id": "a", "kind": "sticker", "picture": "x"},
        {"id": "a", "kind": "words", "text": "a\x00b", **BOX},
        {"id": "a", "kind": "words", "text": "a", "hand": {"rows": []}, **BOX},
        {"id": "a", "kind": "words", "text": "a", "hand": {"rows": [[_line()]] * 41}, **BOX},
        {"id": "a", "kind": "words", "text": "a", "hand": {"rows": [[_line()] * 1_501]}, **BOX},
        {"id": "a", "kind": "words", "text": "a", "hand": {"rows": [[_line(1, 2, 3)]]}, **BOX},
        {"id": "a", "kind": "words", "text": "a", "hand": {"rows": [[_line(1, 0.5)]]}, **BOX},
        {"id": "a", "kind": "ink", "strokes": [3], **BOX},
        {"id": "a", "kind": "photo", "picture": "x", "holes": [[[0.1, 0.2, 0.3]]], **BOX},
        {"id": "a", "kind": "photo", "picture": "x", "piece": [[0.5] * 2_002], **BOX},
        {"id": "a", "kind": "photo", "picture": "x", "rims": [3], **BOX},
        {"id": "a", "kind": "hologram", "much": "x" * 30_000},
    ],
)
def test_nonsense_on_a_page(me: APIClient, thing: dict[str, Any]) -> None:
    body = {"base": 0, "paper": {}, "order": [thing["id"]], "things": [thing]}
    call(me, "put", f"{JOURNAL}/pages/p1/", body, 400)
    assert not Page.objects.exists()


@pytest.mark.parametrize(
    "change",
    [
        {"kind": "spaceship", "key": "a", "data": {}},
        {"kind": "page", "key": "a", "data": {}},
        {"kind": "sticker", "key": "a", "data": {}},
        {"kind": "sticker", "key": "a", "data": {"ratio": None}},
        {"kind": "book", "key": "a", "data": {"name": "a", "size": "a5", "color": 1}},
        {"kind": "palette", "key": "own", "data": {"colors": [-1]}},
        {"kind": "entry", "key": "a", "data": {"planner": "b", "day": "2027-01-06"}},
        {"kind": "entry", "key": "a", "data": ENTITIES["entry"] | {"day": "2027-02-30"}},
        {"kind": "entry", "key": "a", "data": ENTITIES["entry"] | {"begins": 1441}},
        {"kind": "entry", "key": "a", "data": ENTITIES["entry"] | {"kind": "wish"}},
        {"kind": "routine", "key": "a", "data": ENTITIES["routine"] | {"weekdays": [0]}},
        {"kind": "routine", "key": "a", "data": ENTITIES["routine"] | {"boxes": ["box"]}},
        {"kind": "entry", "key": "a", "data": ENTITIES["entry"] | {"boxes": {"box": "🛒"}}},
        {
            "kind": "entry",
            "key": "a",
            "data": ENTITIES["entry"] | {"boxes": {"box": {"color": "red"}}},
        },
        {"kind": "planner", "key": "a", "data": ENTITIES["planner"] | {"names": {"task": 1}}},
        {"kind": "mood", "key": "a", "data": {"mood": "happy"}},
    ],
)
def test_nonsense_otherwise(me: APIClient, change: dict[str, Any]) -> None:
    call(me, "post", f"{JOURNAL}/changes/", {"changes": [{"base": 0, **change}]}, 400)
    assert changed(me)["changes"] == []


def test_too_large(me: APIClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("apps.journal.api.v1.views.MAX_BODY", 10)
    call(me, "post", f"{JOURNAL}/changes/", {"changes": []}, 413)


def test_nobody_elses(me: APIClient) -> None:
    keep(me, book(pages=("p1",)))
    write(me, "p1", THINGS)
    other = client_for("b@example.com", "b")
    assert changed(other) == {"changes": [], "revision": 0, "more": False}
    assert other.get(f"{JOURNAL}/pages/p1/").status_code == 404
    keep(other, book(pages=("p1",), name="Punyaku"))  # the same names, but another journal
    write(other, "p1", THINGS[:1])
    assert call(me, "get", f"{JOURNAL}/pages/p1/")["things"] == THINGS


# ------------------------------------------------------------------------- pictures ----


def png(**extra: Any) -> bytes:
    buffer = io.BytesIO()
    Image.new("RGBA", (30, 20), (255, 0, 0, 90)).save(buffer, "PNG", **extra)
    return buffer.getvalue()


def ask(client: APIClient, name: str, content: bytes, kind: str = "image/png") -> dict[str, Any]:
    wanted = [{"name": name, "size": len(content), "content_type": kind}]
    return call(client, "post", f"{JOURNAL}/pictures/", {"pictures": wanted}, 201)["pictures"][0]


def bring(client: APIClient, name: str, content: bytes, kind: str = "image/png") -> int:
    to = ask(client, name, content, kind)
    assert put(to["url"], content, kind) == 200
    kept = client.post(f"{JOURNAL}/pictures/kept/", {"tokens": [to["token"]]}, format="json")
    return kept.status_code


def test_pictures(me: APIClient) -> None:
    cut = png()
    assert bring(me, "sticker_1", cut) == 204
    photo = jpeg(Image.new("RGB", (60, 40)), 60)
    assert bring(me, "photo_1", photo, "image/jpeg") == 204
    told = {one["key"]: one["data"] for one in changed(me)["changes"]}
    assert told["sticker_1"] == {
        "content_type": "image/png",
        "size": len(cut),
        "width": 30,
        "height": 20,
    }
    assert ask(me, "sticker_1", cut) == {"name": "sticker_1", "url": None, "token": None}
    found = call(me, "get", f"{JOURNAL}/pictures/?names=sticker_1,photo_1,nothing")["pictures"]
    assert {one["name"] for one in found} == {"sticker_1", "photo_1"}
    with default_storage.open(str(Picture.objects.get(key="sticker_1").file)) as file:
        assert file.read() == cut
    other = client_for("b@example.com", "b")
    assert call(other, "get", f"{JOURNAL}/pictures/?names=sticker_1") == {"pictures": []}


def test_a_token_told_twice_and_by_another(me: APIClient) -> None:
    to = ask(me, "s", png())
    put(to["url"], png(), "image/png")
    tokens = {"tokens": [to["token"]]}
    other = client_for("b@example.com", "b")
    call(other, "post", f"{JOURNAL}/pictures/kept/", tokens, 400)
    call(me, "post", f"{JOURNAL}/pictures/kept/", tokens, 204)
    call(me, "post", f"{JOURNAL}/pictures/kept/", tokens, 204)
    call(me, "post", f"{JOURNAL}/pictures/kept/", {"tokens": ["made up"]}, 400)
    assert Picture.objects.count() == 1


def test_one_that_is_wrong_does_not_keep_out_the_others(me: APIClient) -> None:
    tokens = []
    for name, content in (("a", png()), ("b", b"no picture"), ("c", png())):
        to = ask(me, name, content)
        put(to["url"], content, "image/png")
        tokens.append(to["token"])
    call(me, "post", f"{JOURNAL}/pictures/kept/", {"tokens": tokens}, 400)
    assert set(Picture.objects.values_list("key", flat=True)) == {"a", "c"}
    assert {one["key"] for one in changed(me)["changes"]} == {"a", "c"}


def test_many_pages_in_a_few_questions(me: APIClient, django_assert_max_num_queries: Any) -> None:
    keys = [f"p{n}" for n in range(12)]
    book(me, pages=keys)
    for key in keys:
        write(me, key, THINGS)
    with django_assert_max_num_queries(12):
        found = call(me, "get", f"{JOURNAL}/pages/?keys={','.join(keys)}")["pages"]
    assert [one["key"] for one in found] == keys
    assert all(one["things"] == THINGS for one in found)


def test_no_picture_at_all(me: APIClient) -> None:
    assert bring(me, "s", b"hello, I'm no picture") == 400
    said = PngImagePlugin.PngInfo()
    said.add_text("Comment", "at home")
    assert bring(me, "s", png(pnginfo=said)) == 400
    exif = Image.Exif()
    exif[0x010E] = "at home"
    assert bring(me, "s", png(exif=exif)) == 400
    name = {"name": "../s", "size": 3, "content_type": "image/png"}
    call(me, "post", f"{JOURNAL}/pictures/", {"pictures": [name]}, 400)
    assert not Picture.objects.exists()


def test_leaving(me: APIClient, django_capture_on_commit_callbacks: Any) -> None:
    keep(
        me,
        book(pages=("p1",)),
        *({"kind": kind, "key": kind, "data": ENTITIES[kind]} for kind in PLANNED),
    )
    write(me, "p1", THINGS)
    bring(me, "s", png())
    file = str(Picture.objects.get().file)
    with django_capture_on_commit_callbacks(execute=True):
        erase_owner_journal(me.user)  # type: ignore[attr-defined]
        me.user.delete()  # type: ignore[attr-defined]
    assert not default_storage.exists(file)
    planned = (PlanEntry, HabitDay, HabitIcon, Mood, MoodIcon, BoxIcon, Penned)
    for model in (Shelf, Book, Page, Thing, Stroke, Picture, *planned):
        assert not model.objects.exists()


# ------------------------------------------------------------------- shown to others ----

SHOWN_AS = "0193f6c5-0000-7000-8000-000000000001"


def show(
    client: APIClient, base: int = 0, photo: str = "shown_p1_a", page: str = "p1", **data: Any
) -> dict[str, Any]:
    data = {"creation": SHOWN_AS, "photo": photo, **data}
    (kept,) = keep(client, {"kind": "post", "key": page, "base": base, "data": data})
    assert kept["saved"]
    return kept


def bring_page(
    client: APIClient, name: str = "shown_p1_a", size: tuple[int, int] = (60, 80)
) -> None:
    content = jpeg(Image.new("RGB", size), 60)
    for one in (name, f"{name}_s"):
        assert bring(client, one, content, "image/jpeg") == 204


def in_feed(client: APIClient) -> list[dict[str, Any]]:
    found: list[dict[str, Any]] = call(client, "get", "/api/v1/feed/")["results"]
    return found


@pytest.fixture
def other() -> APIClient:
    return client_for("b@example.com", "b")


def test_a_public_page_is_in_the_feed(me: APIClient, other: APIClient) -> None:
    keep(me, book(pages=("p1",), name="Very secret"))
    kept = show(me, public=True, words="Sunday\nat the sea", tags=["Beach", "#washi"])
    assert kept["data"]["public"] is True
    assert in_feed(other) == []  # its picture isn't here yet
    bring_page(me)
    (page,) = in_feed(other)
    assert (page["id"], page["kind"], page["name"]) == (SHOWN_AS, "page", "Sunday")
    assert page["description"] == "Sunday\nat the sea"
    assert page["tags"] == ["beach", "washi"]
    assert [round(one["aspect_ratio"], 2) for one in page["photos"]] == [0.75]
    assert "secret" not in str(page)
    news = call(other, "get", "/api/v1/activity/")["results"]
    assert [one["type"] for one in news] == ["published"]
    # All that's done with a creation.
    call(other, "post", f"/api/v1/feed/{SHOWN_AS}/like/")
    call(other, "post", f"/api/v1/feed/{SHOWN_AS}/collect/")
    seen = call(other, "get", f"/api/v1/feed/{SHOWN_AS}/")
    assert (seen["like_count"], seen["collect_count"]) == (1, 1)
    call(other, "post", f"/api/v1/feed/{SHOWN_AS}/report/", {"reason": "spam"}, 204)
    assert in_feed(other) == []


def test_it_is_none_of_the_creations(me: APIClient) -> None:
    show(me, public=True)
    bring_page(me)
    items = "/api/v1/collection/items/"
    assert call(me, "get", items)["results"] == []
    call(me, "patch", f"{items}{SHOWN_AS}/", {"name": "x"}, 404)
    call(me, "post", items, {"kind": "page", "name": "x"}, 400)


def test_private_again_and_public(me: APIClient, other: APIClient) -> None:
    revision = show(me, public=True)["revision"]
    bring_page(me)
    call(other, "post", f"/api/v1/feed/{SHOWN_AS}/like/")
    first = in_feed(other)[0]["published_at"]
    now = {one["key"]: one for one in changed(me)["changes"]}["p1"]
    assert now["revision"] == revision  # the phone has nothing to fetch
    revision = show(me, revision, public=False)["revision"]
    assert in_feed(other) == []
    call(other, "get", f"/api/v1/feed/{SHOWN_AS}/", status=404)
    show(me, revision, public=True)
    (page,) = in_feed(other)
    assert (page["published_at"], page["like_count"]) == (first, 1)


def test_a_private_page_is_nowhere(me: APIClient) -> None:
    show(me, words="Only for me")
    bring_page(me)
    assert not Item.objects.exists()


@pytest.fixture
def cici() -> APIClient:
    """Follows me."""
    client = client_for("cici@example.com", "cici", name="Cici")
    call(client, "post", "/api/v1/feed/authors/a/follow/")
    return client


def on_my_page(client: APIClient) -> list[dict[str, Any]]:
    """What they see of me where not everything is for everyone."""
    found: list[dict[str, Any]] = call(client, "get", "/api/v1/feed/?author=a")["results"]
    assert in_feed(client) == []  # which is what everyone sees
    return found


def told(client: APIClient) -> list[str]:
    found = call(client, "get", "/api/v1/notifications/")["results"]
    return [one["type"] for one in found]


DOOR = f"/api/v1/people/door/{SHOWN_AS}/"
GUESTS = f"/api/v1/people/guests/{SHOWN_AS}/"


def test_a_page_for_chosen_people(me: APIClient, other: APIClient, cici: APIClient) -> None:
    """The same as for what's made on paper: who is chosen sees it, others find a door."""
    sari = client_for("sari@example.com", "sari", name="Sari")
    chosen = [{"handle": "b", "name": "Budi"}]
    revision = show(me, sight="selected", people=chosen, words="Our trip")["revision"]
    bring_page(me)
    [item] = on_my_page(other)
    assert (item["kind"], item["visibility"]) == ("page", "selected")
    assert call(other, "get", f"/api/v1/journal/shown/{SHOWN_AS}/")["pages"]
    assert told(other) == ["invited"]
    assert on_my_page(cici) == on_my_page(sari) == []
    assert told(cici) == []
    call(cici, "get", f"/api/v1/feed/{SHOWN_AS}/", status=404)
    assert call(cici, "get", DOOR)["state"] == "shut"
    page = APIClient().get(f"/s/{SHOWN_AS}/").content.decode()
    assert "For the people" in page
    assert "Our trip" not in page

    # Who asks is let in there; the page is written once more, and nobody is thrown out by it.
    call(cici, "post", DOOR)
    assert told(me)[0] == "asked_in"
    call(me, "patch", GUESTS, {"add": ["cici"]})
    assert len(on_my_page(cici)) == 1
    revision = show(me, revision, sight="selected", people=chosen, words="Again")["revision"]
    assert len(on_my_page(cici)) == len(on_my_page(other)) == 1

    # Another one in place of the first, chosen in the journal.
    chosen = [{"handle": "sari", "name": "Sari"}]
    revision = show(me, revision, sight="selected", people=chosen)["revision"]
    assert on_my_page(other) == []
    assert len(on_my_page(sari)) == len(on_my_page(cici)) == 1
    assert told(sari) == ["invited"]

    revision = show(me, revision, people=chosen)["revision"]  # private
    assert on_my_page(sari) == []
    call(sari, "get", DOOR, status=404)
    show(me, revision, sight="selected", people=chosen)
    assert len(on_my_page(sari)) == 1
    assert told(sari) == ["invited"]  # once


def test_a_page_for_followers_or_with_the_link(
    me: APIClient, other: APIClient, cici: APIClient
) -> None:
    revision = show(me, sight="followers")["revision"]
    bring_page(me)
    assert (len(on_my_page(cici)), on_my_page(other)) == (1, [])
    assert told(cici) == ["following_published"]
    call(other, "post", "/api/v1/feed/authors/a/follow/")
    assert len(on_my_page(other)) == 1

    revision = show(me, revision, sight="unlisted")["revision"]
    assert on_my_page(other) == on_my_page(cici) == []
    found = call(other, "get", f"/api/v1/feed/{SHOWN_AS}/")
    assert found["visibility"] == "unlisted"
    assert APIClient().get(f"/s/{SHOWN_AS}/").status_code == 200

    # An app that doesn't know of it writes the page without: nobody else sees it then.
    show(me, revision)
    call(other, "get", f"/api/v1/feed/{SHOWN_AS}/", status=404)


def test_who_a_page_is_for_comes_back_as_it_was(me: APIClient) -> None:
    chosen = [{"handle": "b", "name": "Budi"}]
    show(me, sight="selected", people=chosen)
    [row] = [one for one in changed(me)["changes"] if one["kind"] == "post"]
    assert (row["data"]["sight"], row["data"]["people"]) == ("selected", chosen)


def test_the_page_as_it_is_now(
    me: APIClient, other: APIClient, django_capture_on_commit_callbacks: Any
) -> None:
    revision = show(me, public=True)["revision"]
    bring_page(me)
    before = str(Picture.objects.get(key="shown_p1_a").file)
    revision = show(me, revision, photo="shown_p1_b", public=True)["revision"]
    assert in_feed(other)[0]["photos"][0]["aspect_ratio"] == 0.75  # until the new one is here
    with django_capture_on_commit_callbacks(execute=True):
        bring_page(me, "shown_p1_b", (80, 60))
    (photo,) = in_feed(other)[0]["photos"]
    assert round(photo["aspect_ratio"], 2) == 1.33
    assert not default_storage.exists(before)
    gone = {one["key"] for one in changed(me)["changes"] if one["removed"]}
    assert gone == {"shown_p1_a", "shown_p1_a_s"}
    # As it was at first, after all.
    show(me, revision, photo="shown_p1_a", public=True)
    bring_page(me)
    assert in_feed(other)[0]["photos"][0]["aspect_ratio"] == 0.75


def test_a_shown_page_is_torn_out(me: APIClient, other: APIClient) -> None:
    keep(me, book(pages=("p1", "p2")))
    write(me, "p1", THINGS)
    show(me, public=True)
    bring_page(me)
    revision = {one["key"]: one["revision"] for one in changed(me)["changes"]}["p1"]
    page = {one["kind"]: one for one in changed(me)["changes"]}["page"]
    assert revision
    keep(me, {"kind": "page", "key": "p1", "base": page["revision"], "removed": True})
    assert in_feed(other) == []
    assert not Picture.objects.filter(removed_at=None).exists()
    assert Post.objects.get().removed_at


def test_an_id_of_someone_else(me: APIClient, other: APIClient) -> None:
    item = creation(other, "Theirs")
    show(me, public=True, creation=item["id"])
    bring_page(me)
    assert [one["name"] for one in in_feed(me)] == ["Theirs"]
    assert Post.objects.get().creation is None


EMPTY_FRAME: dict[str, Any] = {
    "kind": "frame",
    "id": "f",
    "pose": [70, 50, 0, 1],
    "size": [40, 30],
    "corner": 1.6,
}


def shown_pages(client: APIClient) -> list[dict[str, Any]]:
    found: list[dict[str, Any]] = call(client, "get", f"{JOURNAL}/shown/{SHOWN_AS}/")["pages"]
    return found


def test_several_pages_in_one_post(me: APIClient, other: APIClient) -> None:
    layout = {"width": 148, "height": 210, "things": [EMPTY_FRAME]}
    more = [{"page": "p2", "photo": "shown_p1_b"}, {"page": "p3", "photo": "shown_p1_c"}]
    kept = show(me, public=True, more=more, layouts=[layout, None, None])
    assert kept["data"]["more"] == more
    bring_page(me)
    bring_page(me, "shown_p1_c", (90, 60))
    assert in_feed(other) == []  # one is still on its way
    bring_page(me, "shown_p1_b", (60, 60))
    (page,) = in_feed(other)
    assert [round(one["aspect_ratio"], 2) for one in page["photos"]] == [0.75, 1, 1.5]
    pages = shown_pages(other)
    assert [len(one["layout"].get("things", [])) for one in pages] == [1, 0, 0]
    # One less, in another order; the picture that's left over goes.
    show(me, kept["revision"], public=True, more=more[1:])
    (page,) = in_feed(other)
    assert [round(one["aspect_ratio"], 2) for one in page["photos"]] == [0.75, 1.5]
    assert not Picture.objects.filter(key="shown_p1_b", removed_at=None).exists()


def test_how_it_was_made(me: APIClient, other: APIClient) -> None:
    kept = show(me, public=True, making=True)
    bring_page(me)
    assert shown_pages(other) == [
        {
            "recorded": False,
            "minutes": 0,
            "making": None,
            "layout": {},
            "used": [],
            "swatches": None,
        }
    ]
    stages = jpeg(Image.new("RGB", (240, 160)), 60)
    assert bring(me, "shown_p1_a_m", stages, "image/jpeg") == 204
    assert shown_pages(other)[0]["making"]
    kept = show(me, kept["revision"], public=True)  # not any more
    assert shown_pages(other)[0]["making"] is None
    assert not Picture.objects.filter(key="shown_p1_a_m", removed_at=None).exists()
    show(me, kept["revision"], public=False)
    call(other, "get", f"{JOURNAL}/shown/{SHOWN_AS}/", status=404)
    assert len(shown_pages(me)) == 1


@pytest.mark.parametrize(
    "data",
    [
        {"more": [{"page": "a"}, {"page": "a"}]},
        {"more": [{"photo": "x"}]},
        {"more": [{"page": str(at)} for at in range(10)]},
        {
            "layouts": [
                {"width": 1, "height": 1, "things": [{**EMPTY_FRAME, "kind": "words", "text": "x"}]}
            ]
        },
        {"layouts": [{"width": 1, "things": []}]},
        {"making": "yes"},
        {"sight": "everyone"},
        {"people": [{"name": "Budi"}]},
        {"people": [{"handle": "b"}] * 501},
        {"used": [[{"kind": "washi"}]]},
        {"used": [[{"kind": "washi", "id": "a", "amount": "much"}]]},
        {"used": [[{"kind": "washi", "id": "a"}] * 121]},
    ],
)
def test_nonsense_in_a_post(me: APIClient, data: dict[str, Any]) -> None:
    change = {"kind": "post", "key": "p1", "base": 0, "data": data}
    call(me, "post", f"{JOURNAL}/changes/", {"changes": [change]}, 400)


def test_a_layout_says_nothing_else(me: APIClient) -> None:
    layout = {"width": 1, "height": 1, "things": [{**EMPTY_FRAME, "text": "secret", "line": 5}]}
    kept = show(me, public=True, layouts=[layout])
    assert "secret" not in str(kept["data"])


def test_what_a_page_was_made_with(me: APIClient, other: APIClient) -> None:
    rows = [
        {"kind": "washi", "id": "/2", "amount": 124.5},
        {"kind": "pen", "id": "brush", "says": "secret"},
    ]
    kept = show(me, public=True, used=[rows])
    assert "secret" not in str(kept["data"])
    bring_page(me)
    (page,) = shown_pages(other)
    assert page["used"] == [rows[0], {"kind": "pen", "id": "brush", "amount": None}]
    assert page["swatches"] is None  # still on its way
    look = jpeg(Image.new("RGB", (80, 10)), 60)
    assert bring(me, "shown_p1_a_u", look, "image/jpeg") == 204
    assert shown_pages(other)[0]["swatches"]
    # It isn't for others after all.
    show(me, kept["revision"], public=True, used=[rows], unlisted=True)
    (page,) = shown_pages(other)
    assert (page["used"], page["swatches"]) == ([], None)
    assert not Picture.objects.filter(key="shown_p1_a_u", removed_at=None).exists()


def test_only_one_kind_in_the_feed(me: APIClient, other: APIClient) -> None:
    show(me, public=True)
    bring_page(me)
    creation(me, "On paper")
    draft = call(me, "post", "/api/v1/live/", {"name": "Live one", "visibility": "public"}, 201)
    assert draft

    def kinds(url: str) -> list[str]:
        rows = call(other, "get", url)["results"]
        return [(one.get("creation") or one)["name"] for one in rows]

    for what, names in {
        "page": ["Digital journal"],
        "creation": ["On paper"],
        "made": ["On paper"],
    }.items():
        assert kinds(f"/api/v1/feed/?show={what}") == names
    assert kinds("/api/v1/activity/?show=page") == ["Digital journal"]
    assert kinds("/api/v1/activity/?show=creation") == ["On paper"]
    assert "On paper" not in kinds("/api/v1/activity/?show=live")
    call(other, "post", f"/api/v1/feed/{SHOWN_AS}/collect/")
    assert kinds("/api/v1/feed/collected/?show=page") == ["Digital journal"]
    assert kinds("/api/v1/feed/collected/?show=creation") == []
    call(other, "get", "/api/v1/feed/?show=nope", status=400)
    author = call(other, "get", f"/api/v1/feed/authors/{me.user.profile.handle}/")  # type: ignore[attr-defined]
    assert (author["creations"], author["pages"]) == (1, 1)


# ------------------------------------------------------------------- how it was made ----


def _piece(events: Any = (), **more: Any) -> dict[str, Any]:
    data = gzip.compress(json.dumps({"events": list(events)}).encode())
    return {"began": 5, "data": base64.b64encode(data).decode(), "pictures": [], **more}


def _record(client: APIClient, page: str, key: str, piece: dict[str, Any]) -> Any:
    return client.put(f"{JOURNAL}/recordings/{page}/{key}/", piece, format="json")


def test_the_time_spent_on_a_page(me: APIClient, other: APIClient) -> None:
    write(me, "p1", [])
    day = 1_767_000_000_000
    minute = 60_000
    events = [
        {"t": 0, "all": True},  # was there already
        {"t": 5 * minute, "w": 2_000},  # looked at first, then a line of two seconds
        {"t": 5 * minute + 30_000},
        {"t": 25 * minute + 30_000},  # some tea: a minute of it counts
        {"t": 28 * minute + 30_000, "w": 3 * minute},  # one long line all the while
        {"t": 28 * minute + 40_000, "end": True},
        "nonsense",
    ]
    assert _record(me, "p1", "a", _piece(events, began=day)).status_code == 204
    assert _record(me, "p1", "b", _piece([{"t": 9}], began=day + 9)).status_code == 204
    seconds = 2 + 30 + 60 + 180 + 10
    told = call(me, "get", f"{JOURNAL}/times/")
    assert told == {"pieces": [{"key": "a", "seconds": seconds}]}
    assert call(other, "get", f"{JOURNAL}/times/") == {"pieces": []}
    stats = call(me, "get", "/api/v1/stats/")
    assert (stats["minutes"], stats["timed"], stats["longest"]) == (5, 1, 5)
    assert call(me, "get", "/api/v1/stats/?module=journaling")["minutes"] == 5
    assert call(me, "get", "/api/v1/stats/?module=bonsai")["minutes"] == 0
    assert call(me, "get", "/api/v1/stats/?start=2020-01-01&end=2020-12-31")["minutes"] == 0


def test_a_recording_comes_back_in_order_and_goes_with_its_page(me: APIClient) -> None:
    write(me, "p1", [])
    assert _record(me, "p1", "b", _piece([[2]], began=20)).status_code == 204
    first = _piece([[1]], began=10)
    assert _record(me, "p1", "a", first).status_code == 204
    assert _record(me, "p1", "a", _piece([[9]])).status_code == 204  # stays as it was
    told = me.get(f"{JOURNAL}/recordings/p1/").json()
    assert [one["key"] for one in told["pieces"]] == ["a", "b"]
    assert told["pieces"][0]["data"] == first["data"]
    assert told["more"] is False
    after = me.get(f"{JOURNAL}/recordings/p1/", {"after": "a"}).json()
    assert [one["key"] for one in after["pieces"]] == ["b"]

    page = Page.objects.get(owner__email="a@example.com", key="p1")
    me.post(
        f"{JOURNAL}/changes/",
        {"changes": [{"kind": "page", "key": "p1", "base": page.revision, "removed": True}]},
        format="json",
    )
    assert not Recording.objects.exists()
    assert _record(me, "p1", "c", _piece()).status_code == 204
    assert not Recording.objects.exists()


@pytest.mark.parametrize(
    "data",
    [
        "%%%",
        base64.b64encode(b"no").decode(),
        base64.b64encode(gzip.compress(b"[]")).decode(),
        base64.b64encode(gzip.compress(b'{"events": 1}')).decode(),
        base64.b64encode(gzip.compress(b'{"events": []}')[:-9]).decode(),
        base64.b64encode(gzip.compress(b" " * (25 << 20) + b'{"events": []}')).decode(),
    ],
)
def test_only_a_recording_is_kept(me: APIClient, data: str) -> None:
    assert _record(me, "p1", "a", _piece(data=data)).status_code == 400


def test_a_long_recording_comes_in_parts_and_has_an_end(
    me: APIClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    size = len(base64.b64decode(_piece()["data"]))
    monkeypatch.setattr(recordings, "AT_ONCE", size)
    monkeypatch.setattr(recordings, "MAX_PAGE", size * 2)
    for number, key in enumerate("ab"):
        _record(me, "p1", key, _piece(began=number))
    assert _record(me, "p1", "c", _piece()).status_code == 400
    told = me.get(f"{JOURNAL}/recordings/p1/").json()
    assert ([one["key"] for one in told["pieces"]], told["more"]) == (["a"], True)
    told = me.get(f"{JOURNAL}/recordings/p1/", {"after": "a"}).json()
    assert ([one["key"] for one in told["pieces"]], told["more"]) == (["b"], False)


def test_others_see_how_it_was_made_only_when_they_may(me: APIClient) -> None:
    user, other = User.objects.get(email="a@example.com"), client_for("other@example.com")
    item = Item.objects.create(
        owner=user,
        module="journaling",
        kind=Item.Kind.PAGE,
        name="A page",
        visibility=Item.Visibility.PUBLIC,
        published_at=timezone.now(),
    )
    post = Post.objects.create(
        owner=user, key="p1", public=True, creation=item, more=[{"page": "p2"}]
    )
    thrown = Picture.objects.create(
        owner=user, key="photo_x", file="journal/x.jpg", size=3, width=1, height=1
    )
    _record(me, "p2", "a", _piece(pictures=["photo_x", "photo_gone"]))
    address = f"{JOURNAL}/shown/{item.pk}/recordings"
    assert other.get(f"{address}/1/").status_code == 404
    post.making = True
    post.save()
    told = other.get(f"{address}/1/").json()
    assert [one["key"] for one in told["pieces"]] == ["a"]
    assert [one["name"] for one in told["pictures"]] == [thrown.key]
    assert other.get(f"{address}/0/").json()["pieces"] == []
    assert other.get(f"{address}/2/").status_code == 404
    assert other.get(f"{JOURNAL}/recordings/p2/").json()["pieces"] == []
    Item.objects.filter(pk=item.pk).update(visibility=Item.Visibility.PRIVATE)
    assert other.get(f"{address}/1/").status_code == 404
