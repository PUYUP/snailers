"""Keeping journals: what the app brings, and what changed since it last asked."""

from collections.abc import Iterator, Sequence
from contextlib import contextmanager
from typing import Any, cast

from django.core.files.storage import default_storage
from django.db import models, transaction
from django.utils import timezone
from rest_framework.exceptions import ValidationError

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
    Kept,
    Lettering,
    Page,
    Picture,
    Post,
    Recording,
    Shelf,
    Stamp,
    Sticker,
    Stroke,
    Thing,
    Washi,
)
from apps.users.models import User

FRONT = "front_"  # and the key of its book: the page with what's on the cover
MAX_KEPT = 20_000  # of a kind, for one person: nobody comes near by hand
MAX_PAGES_IN_BOOK = 2_000


class Turn:
    """While someone's journal is written: nobody else does, and each change is counted."""

    def __init__(self, shelf: Shelf) -> None:
        self.owner, self._shelf = shelf.owner, shelf

    def next(self) -> int:
        self._shelf.revision += 1
        return self._shelf.revision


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


# --------------------------------------------------------------- everything but pages ----


def keep(owner: User, changes: Sequence[Json]) -> list[Json]:
    """Each of `changes`, unless it's about something that changed here since `base`: then
    how it is now is told, for the app to bring the two together."""
    with writing(owner) as turn:
        return [_keep_one(turn, change) for change in changes]


def _keep_one(turn: Turn, change: Json) -> Json:
    kind, key = change["kind"], change["key"]
    if kind == "page":
        return _remove_page(turn, change)
    model, shape = KINDS[kind]
    row: Any = _mine(model, turn.owner).filter(key=key).first()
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
        if _mine(model, turn.owner).count() >= MAX_KEPT:
            raise ValidationError({"changes": ["Too many."]})
        row = model(owner=turn.owner, key=key)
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
    if kind == "book":
        _bind(turn, row, pages)
    if kind == "post":
        showing.show(row, turn.next)
    return _told(kind, row, saved=True)


def _throw_away(turn: Turn, row: Any) -> None:
    row.removed_at, row.revision = timezone.now(), turn.next()
    row.save(update_fields=["removed_at", "revision", "updated_at"])
    if isinstance(row, Book):
        for page in row.pages.filter(removed_at=None):
            _clear(turn, page)
    if isinstance(row, Post):
        showing.take_back(row, turn.next)
    if isinstance(row, Sticker | Stamp | Washi):
        made.hide(turn.owner, [row.key])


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
            Page(owner=turn.owner, key=key, book=book, position=at)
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
    Page.objects.filter(owner=turn.owner, key=FRONT + book.key).update(book=book)


def _remove_page(turn: Turn, change: Json) -> Json:
    if not change["removed"]:
        raise ValidationError({"changes": ["A page is written at its own address."]})
    page = Page.objects.filter(owner=turn.owner, key=change["key"]).first()
    if page and page.removed_at is None:
        if page.revision != change["base"] and page.revision:
            return {**_page_header(page), "saved": False}
        _clear(turn, page)
    return {**_gone("page", change["key"], page.revision if page else 0), "saved": True}


def _clear(turn: Turn, page: Page) -> None:
    page.things.all().delete()
    Recording.objects.filter(owner=turn.owner, page=page.key).delete()
    page.removed_at, page.revision = timezone.now(), turn.next()
    page.save(update_fields=["removed_at", "revision", "updated_at"])
    for post in Post.objects.filter(owner=turn.owner, key=page.key, removed_at=None):
        _throw_away(turn, post)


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
            if Page.objects.filter(owner=owner).count() >= MAX_KEPT:
                raise ValidationError({"page": ["Too many pages."]})
            page = Page(owner=owner, key=key)
            if key.startswith(FRONT):
                page.kind = Page.Kind.FRONT
                page.book = Book.objects.filter(owner=owner, key=key.removeprefix(FRONT)).first()
        if page.removed_at or page.revision != base:
            return {**_page_header(page), "saved": False, "missing": []}
        here = dict(Thing.objects.filter(page=page).values_list("key", "pk"))
        places = {name: at for at, name in enumerate(order)}
        try:
            rows = [
                ThingRows(page, places.get(str(one.get("id")), 0), one)
                for one in things
                if isinstance(one, dict) and one.get("id") in places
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

        for column in PAPER.columns:
            setattr(page, column, None if column == "paper_color" else "")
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
    with transaction.atomic():
        # Several queries: nobody writes it in between.
        Shelf.objects.select_for_update().filter(owner=owner).first()
        page = Page.objects.filter(owner=owner, key=key, removed_at=None, revision__gt=0).first()
        if page is None:
            return None
        things = page.things.select_related("lettering").prefetch_related("strokes")
        return {
            "key": page.key,
            "revision": page.revision,
            "paper": PAPER.give(page),
            "things": [thing_data(thing) for thing in things],
        }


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
            rows = rows.prefetch_related("pages")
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
    """Every row goes with the user; the files don't by themselves."""
    names = list(Picture.objects.filter(owner=user).values_list("file", flat=True))

    def delete() -> None:
        for name in names:
            default_storage.delete(name)

    transaction.on_commit(delete)
