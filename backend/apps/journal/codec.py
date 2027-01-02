"""Between what the app sends (the JSON it keeps on the phone) and the columns here.

Each kind says which name of the app goes into which column, and what it has to be. What
isn't named goes into `extra` and comes back as it was, so a newer app loses nothing.
"""

import datetime as dt
import json
import math
import uuid
from collections.abc import Callable, Iterable
from typing import Any

from django.db import models
from rest_framework.exceptions import ValidationError

from apps.journal.models import (
    KEY_LENGTH,
    Book,
    BoxIcon,
    Habit,
    HabitDay,
    HabitIcon,
    Label,
    Layout,
    Lettering,
    Mood,
    MoodIcon,
    Page,
    Palette,
    Paper,
    Penned,
    Picture,
    PlanEntry,
    Planner,
    Post,
    Recall,
    RollUse,
    Routine,
    Stamp,
    Sticker,
    Stroke,
    Tagging,
    Thing,
    Washi,
)
from apps.people.models import MOST_GUESTS

type Json = dict[str, Any]
type Check = Callable[[Any], Any]

MAX_THINGS, MAX_STROKES, MAX_NUMBERS = 5_000, 5_000, 40_000
MAX_TEXT, MAX_EXTRA = 20_000, 20_000
MAX_CUTS, MAX_LOOPS, MAX_LOOP = 1_000, 100, 2_000  # in a photo; in one of them; its numbers
MAX_ROWS, MAX_LINES = 40, 1_500  # of handwriting; drawn in all of them


class Wrong(ValueError):  # noqa: N818
    pass


# ------------------------------------------------------------------ what it has to be ----


def number(value: Any) -> float:
    if isinstance(value, bool) or not isinstance(value, int | float) or not math.isfinite(value):
        raise Wrong("a number")
    if abs(value) > 1e12:
        raise Wrong("a smaller number")
    return float(value)


def whole(value: Any) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or abs(value) >= 1 << 62:
        raise Wrong("a whole number")
    return value


def corners(value: Any) -> int:
    value = whole(value)
    if not 0 <= value <= 15:
        raise Wrong("some of four corners")
    return value


def color(value: Any) -> int:
    value = whole(value)
    if not 0 <= value <= 0xFFFFFFFF:
        raise Wrong("a colour")
    return value


def yes(value: Any) -> bool:
    if not isinstance(value, bool):
        raise Wrong("true or false")
    return value


def moment(value: Any) -> dt.datetime:
    """The app counts milliseconds since 1970."""
    value = whole(value)
    if not 0 <= value < 1 << 42:  # until 2109
        raise Wrong("a moment")
    return dt.datetime.fromtimestamp(value / 1000, tz=dt.UTC)


def place(value: Any) -> int:
    value = whole(value)
    if not 0 <= value < 1 << 31:
        raise Wrong("a place")
    return value


def day(value: Any) -> dt.date:
    try:
        return dt.date.fromisoformat(word(value))
    except ValueError as error:
        raise Wrong("a day") from error


def minutes(value: Any) -> int:
    """Of a day, since midnight."""
    value = whole(value)
    if not 0 <= value <= 24 * 60:
        raise Wrong("minutes of a day")
    return value


def weekday(value: Any) -> int:
    value = whole(value)
    if not 1 <= value <= 7:
        raise Wrong("a day of the week")
    return value


def plan(value: Any) -> str:
    if value not in PlanEntry.Kind.values:
        raise Wrong("plan, task or note")
    return str(value)


def text(longest: int) -> Check:
    def check(value: Any) -> str:
        if not isinstance(value, str) or len(value) > longest or "\x00" in value:
            raise Wrong(f"text of at most {longest}")
        return value

    return check


key, word = text(KEY_LENGTH), text(20)


def identity(value: Any) -> uuid.UUID:
    try:
        return uuid.UUID(key(value))
    except ValueError as error:
        raise Wrong("an id of the server") from error


def many(check: Check, *, most: int = MAX_NUMBERS, exactly: int | None = None) -> Check:
    def all_of(value: Any) -> list[Any]:
        if not isinstance(value, list) or len(value) > most:
            raise Wrong(f"a list of at most {most}")
        if exactly is not None and len(value) != exactly:
            raise Wrong(f"a list of {exactly}")
        return [check(one) for one in value]

    return all_of


def points(value: Any) -> list[float]:
    flat = many(number)(value)
    if len(flat) % 2 or not flat:
        raise Wrong("points")
    return flat


def loop(value: Any) -> list[float]:
    flat = points(value)
    if len(flat) > MAX_LOOP:
        raise Wrong(f"at most {MAX_LOOP} numbers in a line")
    return flat


def objects(most: int) -> Check:
    def check(value: Any) -> list[Json]:
        if not isinstance(value, list) or len(value) > most:
            raise Wrong(f"a list of at most {most}")
        if not all(isinstance(one, dict) for one in value):
            raise Wrong("objects")
        return value

    return check


four = many(number, exactly=4)
# What was cut along on a photo: closed lines, x, y, x, y, ... from 0 to 1.
cut = many(loop, most=MAX_LOOPS)


def _plain(value: Any) -> Any:
    """As the app wrote it."""
    if isinstance(value, uuid.UUID):
        return str(value)
    if isinstance(value, dt.datetime):  # which is a date as well
        return round(value.timestamp() * 1000)
    return value.isoformat() if isinstance(value, dt.date) else value


class Shape:
    """`must` always is there; `may` is left out when it isn't: its column is empty then."""

    def __init__(
        self, must: dict[str, tuple[str, Check]], may: dict[str, tuple[str, Check]] | None = None
    ) -> None:
        self.must, self.may = must, may or {}

    def take(self, data: Any, *, aside: Iterable[str] = ()) -> Json:
        """The columns for `data`; the caller sees to what's named in `aside`."""
        if not isinstance(data, dict):
            raise Wrong("an object")
        columns: Json = {}
        for name, (column, check) in (self.must | self.may).items():
            if name not in data or (data[name] is None and name in self.may):
                if name in self.must:
                    raise Wrong(f"{name}: needed")
                continue
            try:
                columns[column] = check(data[name])
            except Wrong as error:
                raise Wrong(f"{name}: {error}") from error
        known = self.must.keys() | self.may.keys() | set(aside)
        extra = {name: value for name, value in data.items() if name not in known}
        if extra and len(json.dumps(extra)) > MAX_EXTRA:
            raise Wrong("too much we don't know")
        return columns | {"extra": extra}

    def give(self, row: models.Model) -> Json:
        extra: Json = getattr(row, "extra", {})
        data = dict(extra)
        for name, (column, _) in self.must.items():
            data[name] = _plain(getattr(row, column))
        for name, (column, _) in self.may.items():
            if (value := getattr(row, column)) is not None and value != "":
                data[name] = _plain(value)
        return data

    @property
    def columns(self) -> list[str]:
        return [column for column, _ in (self.must | self.may).values()]


# A line of handwriting: each point is how far it is from the one before.
_INK = Shape(
    {"points": ("points", many(whole))},
    {
        "nib": ("nib", word),
        "size": ("size", number),
        "color": ("color", color),
        "press": ("press", text(MAX_NUMBERS)),
    },
)


def hand(value: Any) -> Json:
    """What was written by hand, in rows: kept the way it's told."""
    if not isinstance(value, dict):
        raise Wrong("an object")
    rows = many(objects(MAX_LINES), most=MAX_ROWS)(value.get("rows"))
    lines = [one for row in rows for one in row]
    if not lines or len(lines) > MAX_LINES:
        raise Wrong(f"1 to {MAX_LINES} lines")
    numbers = 0
    for one in lines:
        points = _INK.take(one)["points"]
        if len(points) % 2 or not points:
            raise Wrong("points")
        numbers += len(points)
    if numbers > MAX_NUMBERS:
        raise Wrong("less")
    return {"rows": rows}


# ------------------------------------------------------------------------- a thing ----

_MARKS = {
    "lock": ("locked", yes),
    "print": ("printed", yes),
    "flow": ("flow", word),
    "group": ("group", key),
}

THINGS: dict[str, Shape] = {
    "tape": Shape(
        {"roll": ("roll", key), "width": ("width", number), "line": ("line", points)},
        {"seed": ("seed", whole), **_MARKS},
    ),
    "sticker": Shape({"picture": ("picture", key)}, {"pale": ("pale", yes), **_MARKS}),
    "photo": Shape(
        {"picture": ("picture", key)},
        {
            "look": ("look", word),
            "part": ("part", four),
            "tilt": ("tilt", number),
            "holes": ("holes", many(cut, most=MAX_CUTS)),
            "rims": ("rims", many(word, most=MAX_CUTS)),
            "piece": ("piece", cut),
            "edge": ("edge", word),
            **_MARKS,
        },
    ),
    "ink": Shape({}, _MARKS),
    "frame": Shape(
        {},
        {
            "form": ("form", word),
            "line": ("line_color", color),
            "wide": ("line_width", number),
            "fill": ("fill_color", color),
            "blend": ("blend_color", color),
            "lean": ("lean", word),
            "corner": ("corner", number),
            "square": ("square_corners", corners),
            "drawn": ("outline", points),
            **_MARKS,
        },
    ),
    "words": Shape(
        {"text": ("text", text(MAX_TEXT))},
        {"fitted": ("fitted", yes), "hand": ("hand", hand), **_MARKS},
    ),
}
# A kind of a newer app: its marks, and the rest as it came.
_OTHER = Shape({}, _MARKS)

LETTERING = Shape(
    {},
    {
        "font": ("font", text(80)),
        "letters": ("size", number),
        "color": ("color", color),
        "bold": ("bold", yes),
        "italic": ("italic", yes),
        "underline": ("underline", yes),
        "strike": ("strike", yes),
        "align": ("align", word),
        "rows": ("rows", number),
        "spacing": ("spacing", number),
        "opacity": ("opacity", number),
        "edge": ("edge", number),
        "edgeColor": ("edge_color", color),
        "shadow": ("shadow", word),
        "shadowColor": ("shadow_color", color),
        "back": ("back", word),
        "backColor": ("back_color", color),
        "solid": ("solid", yes),
    },
)
STROKE = Shape(
    {"nib": ("nib", word), "color": ("color", color), "points": ("points", points)},
    {
        "size": ("size", number),
        "seed": ("seed", whole),
        "print": ("stamp", key),
        "press": ("pressures", many(number)),
    },
)


class ThingRows:
    """A thing taken apart: its own row, and those that belong to it."""

    def __init__(self, page: Page, position: int, data: Any) -> None:
        if not isinstance(data, dict):
            raise Wrong("an object")
        kind = word(data.get("kind"))
        shape = THINGS.get(kind, _OTHER)
        boxed = kind in THINGS and kind != "tape"
        aside = {"kind", "id"}
        columns: Json = {}
        if boxed:
            aside |= {"pose", "size"}
            columns = dict(
                zip(("x", "y", "turn", "scale"), four(data.get("pose")), strict=True)
            ) | dict(
                zip(("width", "height"), many(number, exactly=2)(data.get("size")), strict=True)
            )
        self.lettering: Lettering | None = None
        self.strokes: list[Stroke] = []
        if kind == "words":
            aside.add("style")
        if kind == "ink":
            aside.add("strokes")
        self.thing = Thing(
            page=page,
            position=position,
            key=_named(data.get("id")),
            kind=kind,
            **columns,
            **shape.take(data, aside=aside),
        )
        if kind == "words":
            self.lettering = Lettering(thing=self.thing, **LETTERING.take(data.get("style", {})))
        if kind == "ink":
            self.strokes = [
                Stroke(thing=self.thing, position=at, **STROKE.take(one))
                for at, one in enumerate(objects(MAX_STROKES)(data.get("strokes", [])))
            ]


def _named(value: Any) -> str:
    name: str = key(value)
    if not name:
        raise Wrong("an id")
    return name


def thing_data(row: Thing) -> Json:
    """As the app wrote it. `row` has its lettering and strokes at hand."""
    data: Json = {"kind": row.kind, "id": row.key} | THINGS.get(row.kind, _OTHER).give(row)
    if row.kind in THINGS and row.kind != "tape":
        data |= {"pose": [row.x, row.y, row.turn, row.scale], "size": [row.width, row.height]}
    if row.kind == "words":
        data["style"] = LETTERING.give(row.lettering)
    if row.kind == "ink":
        data["strokes"] = [STROKE.give(one) for one in row.strokes.all()]
    return data


# --------------------------------------------------------------- everything but pages ----

PAPER = Shape(
    {},
    {
        "color": ("paper_color", color),
        "ruling": ("ruling", word),
        "photo": ("paper_photo", key),
        "gone": ("gone", many(key, most=500)),
        "since": ("since", day),
    },
)

MORE_PAGES, BOXES, USED = 9, 200, 120  # in a post; on a page of it; what it was made with


def sight(value: Any) -> str:
    if value not in Post.FOR_SOME:
        raise Wrong("one of " + ", ".join(Post.FOR_SOME))
    return str(value)


def chosen(value: Any) -> list[Json]:
    """People by their @handle, with the name the app shows them by."""
    return [
        {"handle": text(40)(one.get("handle")), "name": text(150)(one.get("name", ""))}
        for one in objects(MOST_GUESTS)(value)
    ]


def more_pages(value: Any) -> list[Json]:
    """The pages after the first one in a post."""
    pages = []
    for one in objects(MORE_PAGES)(value):
        page = {"page": _named(one.get("page"))}
        if one.get("photo") is not None:
            page["photo"] = key(one["photo"])
        pages.append(page)
    if len({page["page"] for page in pages}) != len(pages):
        raise Wrong("different pages")
    return pages


def layouts(value: Any) -> list[Json | None]:
    """Where something is on each page of a post: only boxes, never what was in them."""

    def box(one: Any) -> Json:
        if not isinstance(one, dict) or one.get("kind") != "frame":
            raise Wrong("only frames")
        kept: Json = {
            "kind": "frame",
            "id": _named(one.get("id")),
            "pose": four(one.get("pose")),
            "size": many(number, exactly=2)(one.get("size")),
        }
        for name, check in {"form": word, "corner": number, "drawn": points}.items():
            if one.get(name) is not None:
                kept[name] = check(one[name])
        return kept

    def layout(one: Any) -> Json | None:
        if one is None:
            return None
        if not isinstance(one, dict):
            raise Wrong("an object")
        return {
            "width": number(one.get("width")),
            "height": number(one.get("height")),
            "things": many(box, most=BOXES)(one.get("things")),
        }

    if len(json.dumps(value)) > 200_000:
        raise Wrong("less")
    return many(layout, most=MORE_PAGES + 1)(value)


def used(value: Any) -> list[list[Json] | None]:
    """What each page of a post was made with: so much of what, and never what it says."""

    def row(one: Any) -> Json:
        if not isinstance(one, dict):
            raise Wrong("an object")
        kept: Json = {"kind": word(one.get("kind")), "id": key(one.get("id"))}
        if one.get("amount") is not None:
            kept["amount"] = number(one["amount"])
        return kept

    def page(one: Any) -> list[Json] | None:
        return None if one is None else many(row, most=USED)(one)

    return many(page, most=MORE_PAGES + 1)(value)


# How a mood, a habit or a box is shown.
_LOOKS: dict[str, tuple[str, Check]] = {
    "picture": ("picture", key),
    "ratio": ("ratio", number),
    "color": ("color", color),
    "chosen": ("chosen_color", color),
}
_ICON = _LOOKS | {"planner": ("planner", key), "day": ("day", day)}
_BOX = Shape({}, {**_LOOKS, "alone": ("alone", yes)})


def by_word(check: Check) -> Check:
    """Something for each part of a page, or of a box."""

    def all_of(value: Any) -> Json:
        if not isinstance(value, dict) or len(value) > 20:
            raise Wrong("an object with at most 20 names")
        return {word(name): check(one) for name, one in value.items()}

    return all_of


def box(value: Any) -> Json:
    """How one looks: kept the way it's told."""
    _BOX.take(value)
    return dict(value)


# What something in a planner says and when it is, on one day or on many.
_PLANNED: dict[str, tuple[str, Check]] = {
    "text": ("text", text(5000)),
    "place": ("place", place),
    "begins": ("begins", minutes),
    "ends": ("ends", minutes),
    "remind": ("remind", place),
    "boxes": ("boxes", by_word(box)),
    "hand": ("hand", hand),
}

KINDS: dict[str, tuple[type[models.Model], Shape]] = {
    "book": (
        Book,
        Shape(
            {"name": ("name", text(100)), "size": ("size", word), "color": ("color", color)},
            {
                "pattern": ("pattern", word),
                "sticker": ("sticker", key),
                "scattered": ("scattered", yes),
                "named": ("named", yes),
                "photo": ("photo", key),
                "source": ("source", key),
                "part": ("part", four),
                "thrown": ("thrown_at", moment),
                "from": ("thrown_from", key),
                "place": ("thrown_place", place),
            },
        ),
    ),
    "sticker": (Sticker, Shape({"ratio": ("ratio", number)})),
    "stamp": (Stamp, Shape({})),
    "washi": (
        Washi,
        Shape(
            {
                "color": ("color", color),
                "pictures": ("pictures", many(key, most=50)),
                "size": ("size", number),
                "gap": ("gap", number),
                "lay": ("lay", word),
            }
        ),
    ),
    "paper": (Paper, Shape({"average": ("average", color), "strength": ("strength", number)})),
    "layout": (
        Layout,
        Shape(
            {
                "name": ("name", text(100)),
                "width": ("width", number),
                "height": ("height", number),
                "things": ("things", objects(MAX_THINGS)),
            }
        ),
    ),
    "palette": (Palette, Shape({"colors": ("colors", many(color, most=200))})),
    "tags": (Tagging, Shape({"words": ("words", many(text(40), most=100))})),
    "post": (
        Post,
        Shape(
            {},
            {
                "public": ("public", yes),
                "sight": ("sight", sight),
                "people": ("people", chosen),
                "words": ("words", text(500)),
                "tags": ("tags", many(text(50), most=20)),
                "creation": ("shown_as", identity),
                "photo": ("photo", key),
                "more": ("more", more_pages),
                "layouts": ("layouts", layouts),
                "making": ("making", yes),
                "used": ("used", used),
                "unlisted": ("unlisted", yes),
            },
        ),
    ),
    "label": (
        Label,
        Shape(
            {},
            {
                "name": ("name", text(100)),
                "day": ("day", day),
                "tab": ("tab", word),
                "word": ("tab_text", text(40)),
                "answers": ("answers", key),
            },
        ),
    ),
    "recall": (
        Recall,
        Shape(
            {"page": ("page", key), "day": ("day", day), "at": ("at", minutes)},
            {
                "things": ("things", many(key, most=MAX_THINGS)),
                "yearly": ("yearly", yes),
                "words": ("words", text(2000)),
                "since": ("since", day),
                "seen": ("seen", day),
            },
        ),
    ),
    "roll": (RollUse, Shape({"used": ("used", number)})),
    "planner": (
        Planner,
        Shape(
            {"each": ("each", text(10))},
            {
                "title": ("title_font", text(80)),
                "text": ("text_font", text(80)),
                "color": ("color", color),
                "soft": ("soft_color", color),
                "paper": ("paper_color", color),
                "ruling": ("ruling", word),
                "tick": ("tick", word),
                "round": ("round_boxes", yes),
                "sections": ("sections", many(word, most=20)),
                "hours": ("hours", many(minutes, most=48)),
                "gathers": ("gathers", many(key, most=50)),
                "names": ("names", by_word(text(100))),
                "penned": ("penned", yes),
            },
        ),
    ),
    "entry": (
        PlanEntry,
        Shape(
            {"planner": ("planner", key), "day": ("day", day), "kind": ("kind", plan)},
            {**_PLANNED, "done": ("done", yes), "routine": ("routine", key)}
            | {"skipped": ("skipped", yes)},
        ),
    ),
    "routine": (
        Routine,
        Shape(
            {"planner": ("planner", key), "kind": ("kind", plan), "since": ("since", day)},
            {
                **_PLANNED,
                "weekdays": ("weekdays", many(weekday, most=7)),
                "until": ("until", day),
            },
        ),
    ),
    "habit": (
        Habit,
        Shape(
            {"name": ("name", text(60))},
            {
                "planner": ("planner", key),
                "icon": ("icon", word),
                "place": ("place", place),
                "since": ("since", day),
                "until": ("until", day),
            },
        ),
    ),
    "habitday": (
        HabitDay,
        Shape({"habit": ("habit", key), "day": ("day", day)}, {"planner": ("planner", key)}),
    ),
    "mood": (
        Mood,
        Shape({"day": ("day", day), "mood": ("mood", word)}, {"planner": ("planner", key)}),
    ),
    "moodicon": (MoodIcon, Shape({"mood": ("mood", word)}, _ICON)),
    "habiticon": (HabitIcon, Shape({"habit": ("habit", key)}, _ICON)),
    "boxicon": (BoxIcon, Shape({"part": ("part", word)}, {**_ICON, "alone": ("alone", yes)})),
    "penned": (Penned, Shape({"word": ("word", text(100)), "hand": ("hand", hand)})),
}
PICTURE = Shape(
    {
        "content_type": ("content_type", text(40)),
        "size": ("size", whole),
        "width": ("width", whole),
        "height": ("height", whole),
    }
)
# Those that only come from here.
GIVEN: dict[str, tuple[type[models.Model], Shape]] = {"picture": (Picture, PICTURE)}


def refuse(where: str, error: Wrong) -> ValidationError:
    return ValidationError({where: [str(error)]})
