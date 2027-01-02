"""Keeping journals: what the app brings, and what changed since it last asked."""

import datetime as dt
import math
import re
from collections import defaultdict
from collections.abc import Iterator, Sequence
from contextlib import contextmanager
from itertools import batched, pairwise
from typing import Any, cast

from django.db import models, transaction
from django.db.models import Count, Prefetch, Q, prefetch_related_objects
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from apps.core.media import forget_files
from apps.journal import made, showing
from apps.journal.codec import (
    GIVEN,
    KINDS,
    MAX_THINGS,
    PAPER,
    Json,
    ThingRows,
    Wrong,
    refuse,
    thing_data,
)
from apps.journal.models import (
    Book,
    BoxIcon,
    Habit,
    HabitDay,
    HabitIcon,
    Kept,
    Label,
    Lettering,
    Mood,
    MoodIcon,
    Page,
    Picture,
    PlanEntry,
    Planner,
    Post,
    Recall,
    Recording,
    RollUse,
    Routine,
    Shelf,
    Stamp,
    Sticker,
    Stroke,
    Thing,
    Washi,
)
from apps.users.models import User

# These and the key of a book: the page with what's on its cover, and the one that says how those
# of a planner are set out.
OF_BOOK = {"front_": Page.Kind.FRONT, "pattern_": Page.Kind.PATTERN}
# A page of a planner says itself which day it's for: two phones make the same one.
DATED = re.compile(r"plan_.+_(\d{8})")
PLANNED = "plan."  # a thing on it that shows what's planned begins with this
MAX_KEPT = 20_000  # of a kind, for one person: nobody comes near by hand
MAX_KEPT_DAILY = 100_000  # of what someone can fill in many times a day, for years
MAX_NAMES = 200_000  # the same, with those that were thrown away
MAX_PAGES_IN_BOOK = 2_000
MAX_READ = 3_000_000  # characters, about: how much of the pages asked for goes in one answer
PAGES_AT_ONCE = 8  # read together, before looking whether that's enough
NAMES_STAY = dt.timedelta(days=60)
BIN_STAYS = dt.timedelta(days=30)


class Turn:
    """While someone's journal is written: nobody else does, and each change is counted."""

    def __init__(self, shelf: Shelf) -> None:
        self.owner, self._shelf = shelf.owner, shelf
        self._rows: dict[tuple[str, str], Any] = {}
        self._asked: set[type[models.Model]] = set()

    def next(self) -> int:
        self._shelf.revision += 1
        return self._shelf.revision

    def look_up(self, changes: Sequence[Json]) -> None:
        """What's here of all of them at once: there can be hundreds."""
        wanted: dict[str, set[str]] = defaultdict(set)
        for change in changes:
            wanted[change["kind"]].add(change["key"])
        for kind, keys in wanted.items():
            if kind in KINDS:
                self._rows |= dict.fromkeys((kind, key) for key in keys)
                rows = _mine(KINDS[kind][0], self.owner).filter(key__in=keys)
                self._rows |= {(kind, row.key): row for row in rows}

    def row(self, kind: str, key: str) -> Any:
        if (kind, key) not in self._rows:
            self._rows[kind, key] = _mine(KINDS[kind][0], self.owner).filter(key=key).first()
        return self._rows[kind, key]

    def made(self, kind: str, row: Any) -> None:
        self._rows[kind, row.key] = row

    def forget(self, kind: str, keys: Sequence[str]) -> None:
        """They changed, but not through `row`."""
        for key in keys:
            self._rows.pop((kind, key), None)

    def has_room(self, model: type[models.Model]) -> bool:
        """For one more; asked once, as a few too many do no harm."""
        if model in self._asked:
            return True
        self._asked.add(model)
        return has_room(model, self.owner)


@contextmanager
def writing(owner: User) -> Iterator[Turn]:
    with transaction.atomic():
        Shelf.objects.get_or_create(owner=owner)
        shelf = Shelf.objects.select_for_update().get(owner=owner)
        shelf.owner = owner
        before = shelf.revision
        yield Turn(shelf)
        if shelf.revision != before:
            shelf.save(update_fields=["revision"])


def _mine(model: type[models.Model], owner: User) -> models.QuerySet[Any]:
    return model._default_manager.filter(owner=owner)


def has_room(model: type[models.Model], owner: User) -> bool:
    here = Count("pk", filter=Q(removed_at=None))
    count = _mine(model, owner).aggregate(here=here, all=Count("pk"))
    most = (
        MAX_KEPT_DAILY if model in (PlanEntry, HabitDay, HabitIcon, MoodIcon, BoxIcon) else MAX_KEPT
    )
    return bool(count["here"] < most and count["all"] < MAX_NAMES)


# --------------------------------------------------------------- everything but pages ----


def keep(owner: User, changes: Sequence[Json]) -> list[Json]:
    """Each of `changes`, unless it's about something that changed here since `base`: then
    how it is now is told, for the app to bring the two together."""
    with writing(owner) as turn:
        turn.look_up(changes)
        return [_keep_one(turn, change) for change in changes]


def _keep_one(turn: Turn, change: Json) -> Json:
    kind, key = change["kind"], change["key"]
    if kind == "page":
        return _remove_page(turn, change)
    model, shape = KINDS[kind]
    row: Any = turn.row(kind, key)
    if row is not None and row.revision != change["base"]:
        if change["removed"] and row.removed_at:  # both threw it away: nothing to settle
            return _told(kind, row, saved=True)
        return _told(kind, row, saved=False)
    if change["removed"]:
        if row is None:
            return {**_gone(kind, key, 0), "saved": True}
        if row.removed_at is None:
            _throw_away(turn, row)
        return _told(kind, row, saved=True)
    if row is None:
        if not turn.has_room(model):
            raise ValidationError({"changes": ["Too many."]})
        row = model(owner=turn.owner, key=key)
    chosen = row.chosen if isinstance(row, Post) else []
    data = change["data"] or {}
    pages = data.get("pages") if kind == "book" else None
    try:
        columns = shape.take(data, aside=("pages",) if kind == "book" else ())
        for column in shape.columns:  # what isn't there any more
            field = cast(Any, model._meta.get_field(column))
            setattr(row, column, None if field.null else field.get_default())
        for column, value in columns.items():
            setattr(row, column, value)
    except Wrong as error:
        raise refuse(f"{kind} {key}", error) from error
    row.removed_at = None
    row.revision = turn.next()
    row.save()
    turn.made(kind, row)
    if kind == "book":
        _bind(turn, row, pages)
    if kind == "post":
        showing.show(row, turn.next, chosen=chosen)
    return _told(kind, row, saved=True)


def _throw_away(turn: Turn, row: Any) -> None:
    row.removed_at, row.revision = timezone.now(), turn.next()
    row.save(update_fields=["removed_at", "revision", "updated_at"])
    if isinstance(row, Book):
        # Only what's on its cover goes with it. Of its pages the app says so itself: one can be
        # on its way to another book, which may not have come through yet.
        _clear(turn, list(row.pages.filter(removed_at=None, kind__in=OF_BOOK.values())))
        _forget_plans(turn, row.key)
    if isinstance(row, Post):
        showing.take_back(row, turn.next)
    if isinstance(row, Sticker | Stamp | Washi):
        made.hide(turn.owner, [row.key])


def _forget_plans(turn: Turn, planner: str) -> None:
    """All that was kept in a planner goes with it: what was planned, its habits, its moods and
    how they're shown. There can be thousands."""
    now = timezone.now()
    for kind, model, of in (
        ("planner", Planner, "key"),
        ("entry", PlanEntry, "planner"),
        ("routine", Routine, "planner"),
        ("habit", Habit, "planner"),
        ("habitday", HabitDay, "planner"),
        ("mood", Mood, "planner"),
        ("moodicon", MoodIcon, "planner"),
        ("habiticon", HabitIcon, "planner"),
        ("boxicon", BoxIcon, "planner"),
    ):
        rows = list(_mine(model, turn.owner).filter(removed_at=None, **{of: planner}))
        for row in rows:
            row.removed_at, row.updated_at, row.revision = now, now, turn.next()
        model._default_manager.bulk_update(
            rows, ["removed_at", "updated_at", "revision"], batch_size=500
        )
        turn.forget(kind, [row.key for row in rows])


def _day_of(key: str) -> dt.date | None:
    if not (dated := DATED.fullmatch(key)):
        return None
    try:
        return dt.datetime.strptime(dated[1], "%Y%m%d").date()
    except ValueError:
        return None


def _bind(turn: Turn, book: Book, keys: Any) -> None:
    """The pages of a book in their order. One that isn't here yet gets its place already."""
    if (
        not isinstance(keys, list)
        or len(keys) > MAX_PAGES_IN_BOOK
        or not all(isinstance(key, str) and 0 < len(key) <= 80 for key in keys)
        or len(set(keys)) != len(keys)
    ):
        raise ValidationError({f"book {book.key}": ["pages: a list of different ids"]})
    here = {page.key: page for page in Page.objects.filter(owner=turn.owner, key__in=keys)}
    Page.objects.bulk_create(
        [
            Page(owner=turn.owner, key=key, book=book, position=at, day=_day_of(key))
            for at, key in enumerate(keys)
            if key not in here
        ]
    )
    moved = []
    for at, key in enumerate(keys):
        page = here.get(key)
        if page and (page.book_id != book.pk or page.position != at):
            page.book, page.position = book, at
            moved.append(page)
    Page.objects.bulk_update(moved, ["book", "position"])
    whole = [mark + book.key for mark in OF_BOOK]
    Page.objects.filter(owner=turn.owner, key__in=whole).update(book=book)


def _remove_page(turn: Turn, change: Json) -> Json:
    if not change["removed"]:
        raise ValidationError({"changes": ["A page is written at its own address."]})
    page = Page.objects.filter(owner=turn.owner, key=change["key"]).first()
    if page and page.removed_at is None:
        if page.revision != change["base"] and page.revision:
            return {**_page_header(page), "saved": False}
        _clear(turn, [page])
    return {**_gone("page", change["key"], page.revision if page else 0), "saved": True}


def _clear(turn: Turn, pages: list[Page]) -> None:
    """Torn out: only their names stay. A book can have hundreds."""
    keys = [page.key for page in pages]
    Thing.objects.filter(page__in=pages).delete()
    Recording.objects.filter(owner=turn.owner, page__in=keys).delete()
    now = timezone.now()
    for page in pages:
        page.removed_at, page.updated_at, page.revision = now, now, turn.next()
    Page.objects.bulk_update(pages, ["removed_at", "updated_at", "revision"], batch_size=500)
    posts = Post.objects.filter(owner=turn.owner, key__in=keys, removed_at=None)
    for post in posts.select_related("creation"):
        _throw_away(turn, post)
    for label in Label.objects.filter(owner=turn.owner, key__in=keys, removed_at=None):
        _throw_away(turn, label)
    recalls = Recall.objects.filter(owner=turn.owner, page__in=keys, removed_at=None)
    for recall in recalls:
        _throw_away(turn, recall)
    turn.forget("post", keys)
    turn.forget("label", keys)
    turn.forget("recall", [recall.key for recall in recalls])


def _told(kind: str, row: Any, *, saved: bool) -> Json:
    return {**_entry(kind, row), "saved": saved}


def _entry(kind: str, row: Any) -> Json:
    if row.removed_at:
        return _gone(kind, row.key, row.revision)
    data = (KINDS | GIVEN)[kind][1].give(row)
    if kind == "book":
        data["pages"] = [
            page.key
            for page in row.pages.all()
            if page.removed_at is None and page.kind == Page.Kind.PAGE
        ]
    return {
        "kind": kind,
        "key": row.key,
        "revision": row.revision,
        "removed": False,
        "data": data,
    }


def _gone(kind: str, key: str, revision: int) -> Json:
    return {"kind": kind, "key": key, "revision": revision, "removed": True, "data": {}}


def _page_header(page: Page) -> Json:
    return {
        "kind": "page",
        "key": page.key,
        "revision": page.revision,
        "removed": page.removed_at is not None,
        "data": {},
    }


# ------------------------------------------------------------------------- one page ----


def write_page(
    owner: User, key: str, *, base: int, paper: Json, order: list[str], things: Sequence[Any]
) -> Json:
    """What's on a page now: `order` names all of it from the lowest to the topmost, `things`
    is what's new or changed. Not saved if the page changed here since `base`, or if `order`
    names things that never came (`missing`)."""
    if len(order) > MAX_THINGS or len(set(order)) != len(order):
        raise ValidationError({"order": [f"At most {MAX_THINGS} different ids."]})
    with writing(owner) as turn:
        page = Page.objects.filter(owner=owner, key=key).select_related("book").first()
        if page is None:
            if not has_room(Page, owner):
                raise ValidationError({"page": ["Too many pages."]})
            page = Page(owner=owner, key=key, day=_day_of(key))
            for mark, kind in OF_BOOK.items():
                if key.startswith(mark):
                    page.kind = kind
                    of = Book.objects.filter(owner=owner, key=key.removeprefix(mark))
                    page.book = of.first()
        if page.removed_at or page.revision != base:
            return {**_page_header(page), "saved": False, "missing": []}
        here = dict(Thing.objects.filter(page=page).values_list("key", "pk"))
        places = {name: at for at, name in enumerate(order)}
        try:
            rows = [
                ThingRows(page, places.get(str(one.get("id")), 0), one)
                for one in things
                if isinstance(one, dict) and isinstance(one.get("id"), str) and one["id"] in places
            ]
            columns = PAPER.take(paper)
        except Wrong as error:
            raise refuse("things", error) from error
        fresh = {one.thing.key for one in rows}
        if len(fresh) != len(rows):
            raise ValidationError({"things": ["The same thing twice."]})
        missing = [name for name in order if name not in here and name not in fresh]
        if missing:
            return {**_page_header(page), "saved": False, "missing": missing}

        blank = Page()
        for column in PAPER.columns:
            setattr(page, column, getattr(blank, column))
        for column, value in columns.items():
            setattr(page, column, value)
        page.revision = turn.next()
        page.save()
        gone = [pk for name, pk in here.items() if name not in places or name in fresh]
        Thing.objects.filter(pk__in=gone).delete()
        _reorder(page, places, fresh)
        Thing.objects.bulk_create([one.thing for one in rows], batch_size=500)
        Lettering.objects.bulk_create([one.lettering for one in rows if one.lettering])
        Stroke.objects.bulk_create(
            [stroke for one in rows for stroke in one.strokes], batch_size=500
        )
        return {**_page_header(page), "saved": True, "missing": []}


def _reorder(page: Page, places: dict[str, int], fresh: set[str]) -> None:
    moved = []
    for thing in Thing.objects.filter(page=page).only("pk", "key", "position"):
        if thing.key not in fresh and thing.position != places[thing.key]:
            thing.position = places[thing.key]
            moved.append(thing)
    Thing.objects.bulk_update(moved, ["position"], batch_size=500)


def read_page(owner: User, key: str) -> Json | None:
    pages, _missing = read_pages(owner, [key])
    return pages[0] if pages else None


def read_pages(owner: User, keys: Sequence[str]) -> tuple[list[Json], list[str]]:
    """Those pages, as many of them as go in one answer, and the ones that aren't here."""
    with transaction.atomic():
        # Several queries: nobody writes them in between.
        Shelf.objects.select_for_update().filter(owner=owner).first()
        mine = Page.objects.filter(owner=owner, removed_at=None, revision__gt=0)
        here = {page.key: page for page in mine.filter(key__in=keys)}
        found: list[Json] = []
        size = 0
        wanted = [here[key] for key in dict.fromkeys(keys) if key in here]
        for at, page in enumerate(wanted):
            if size > MAX_READ:
                break
            if at % PAGES_AT_ONCE == 0:
                prefetch_related_objects(
                    wanted[at : at + PAGES_AT_ONCE],
                    Prefetch("things", Thing.objects.select_related("lettering")),
                    "things__strokes",
                )
            found.append(
                {
                    "key": page.key,
                    "revision": page.revision,
                    "paper": PAPER.give(page),
                    "things": [thing_data(thing) for thing in page.things.all()],
                }
            )
            size += sum(
                300 + 12 * sum(len(stroke["points"]) for stroke in thing.get("strokes", ()))
                for thing in found[-1]["things"]
            )
        return found, [key for key in keys if key not in here]


# ------------------------------------------------------------------------ what's new ----


def changes(owner: User, *, after: int, most: int) -> Json:
    """All that changed since `after`, the oldest first. Of a page only that it did."""
    shelf = Shelf.objects.filter(owner=owner).first()
    if shelf is None or shelf.revision <= after:
        return {"changes": [], "revision": shelf.revision if shelf else 0, "more": False}
    found: list[tuple[str, Kept]] = []
    models_of: dict[str, Any] = {name: model for name, (model, _) in (KINDS | GIVEN).items()}
    for kind, model in (models_of | {"page": Page}).items():
        rows = _mine(model, owner).filter(revision__gt=after).order_by("revision")
        if kind == "book":
            pages = Page.objects.only("key", "book", "position", "kind", "removed_at")
            rows = rows.prefetch_related(Prefetch("pages", pages))
        found += [(kind, row) for row in rows[: most + 1]]
    found.sort(key=lambda one: one[1].revision)
    more = len(found) > most
    found = found[:most]
    return {
        "changes": [
            _page_header(cast(Page, row)) if kind == "page" else _entry(kind, row)
            for kind, row in found
        ],
        # What's written meanwhile is newer than the shelf was, so it comes the next time.
        "revision": found[-1][1].revision if more else shelf.revision,
        "more": more,
    }


# ---------------------------------------------------------------------------- goodbye ----


def erase_owner_journal(user: User) -> None:
    """Every row goes with the user; the files don't by themselves. What's on the pages goes
    first: there's so much of it that it's better not to look at it one by one."""
    forget_files(Picture.objects.filter(owner=user).values_list("file", flat=True))
    on_pages = Thing.objects.filter(page__owner=user)
    for rows in (
        Stroke.objects.filter(thing__in=on_pages),
        Lettering.objects.filter(thing__in=on_pages),
        on_pages,
    ):
        rows._raw_delete(rows.db)


def empty_bins() -> int:
    """What has been in the bin for long enough. Here and not in the app: a phone can have any
    date, so the one it says it was thrown away on isn't enough either. The washi on it is used
    up all the same, as the app counts it."""
    before = timezone.now() - BIN_STAYS
    late = Book.objects.filter(thrown_at__lt=before, updated_at__lt=before, removed_at=None)
    count = 0
    for owner in User.objects.filter(pk__in=late.values("owner")):
        with writing(owner) as turn:
            for book in late.filter(owner=owner):
                pages = list(book.pages.filter(removed_at=None))
                _use_up(turn, pages)
                _clear(turn, pages)
                _throw_away(turn, book)
                count += 1
    return count


def _use_up(turn: Turn, pages: list[Page]) -> None:
    used: dict[str, float] = defaultdict(float)
    tapes = Thing.objects.filter(page__in=pages, kind="tape")
    # The washi that belongs to a planner doesn't come from a roll.
    own = tapes.exclude(key__startswith=PLANNED)
    for roll, line in own.values_list("roll", "line"):
        spots = list(batched(line or [], 2, strict=False))
        used[roll] += sum(math.dist(a, b) for a, b in pairwise(spots))
    for roll, length in used.items():
        row = turn.row("roll", roll) or RollUse(owner=turn.owner, key=roll, used=0)
        row.used = length if row.removed_at else row.used + length
        row.removed_at, row.revision = None, turn.next()
        row.save()


def forget_old_names() -> int:
    """Of pages others see, each time they changed the pictures from before are thrown away.
    A phone only has to hear of that for a while."""
    before = timezone.now() - NAMES_STAY
    old = Picture.objects.filter(removed_at__lt=before, key__startswith=showing.SHOWN)
    return old.delete()[0]
