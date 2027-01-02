"""
Everything someone keeps here, to take along: rows for spreadsheets, and their photos. The app
asks for one part after another and puts them into a ZIP on the phone; photos go from the
storage straight to it.

What a cell means is up to the app, which has the words in every language: the names of columns
and values such as "consumable" are given as they are. The digital journal isn't in here: the
app has it, and draws its pages.
"""

import datetime as dt
import re
import uuid
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from decimal import Decimal
from pathlib import PurePosixPath
from typing import Any

from django.db.models import BigAutoField, OuterRef, QuerySet, Subquery, Sum
from django.db.models.fields.files import FieldFile
from rest_framework.exceptions import ValidationError

from apps.collection.models import Item, ItemPart, ItemPhoto, Lot, StockMovement, Usage
from apps.collection.queries import how_many
from apps.comments.models import Comment, CommentPhoto
from apps.comments.queries import by_itself
from apps.feed.models import Collect, Follow, Like, TagFollow
from apps.feed.queries import openable_creations, reachable_creations
from apps.live.models import LiveSession, LiveUpdate
from apps.people.models import CircleMember, Guest
from apps.sound.models import Kept, Share
from apps.users.models import Profile, User
from apps.video.models import KeptVideo

AT_ONCE = 100  # rows of a part


@dataclass(frozen=True)
class File:
    path: str  # in the ZIP
    file: FieldFile


@dataclass(frozen=True)
class Table:
    columns: Sequence[str]
    rows: Callable[[User], QuerySet[Any]]
    row: Callable[[Any], Sequence[Any]]
    file: Callable[[Any], File | None] = lambda _row: None


@dataclass(frozen=True)
class Part:
    table: str
    columns: Sequence[str]
    rows: list[list[str]] = field(default_factory=list)
    files: list[File] = field(default_factory=list)
    next: str | None = None


# -------------------------------------------------------------------------- the rows ----


def _mine(user: User, *kinds: str) -> QuerySet[Item]:
    return Item.objects.filter(
        owner=user, kind__in=kinds, archived_at__isnull=True
    ).prefetch_related("tags")  # type: ignore[misc]


def _materials(user: User) -> QuerySet[Item]:
    parts = ItemPart.objects.filter(item=OuterRef("pk")).order_by().values("item")
    return _mine(user, Item.Kind.CONSUMABLE, Item.Kind.DURABLE).annotate(
        left=Subquery(parts.annotate(n=Sum("quantity")).values("n"))
    )


def _creations(user: User) -> QuerySet[Item]:
    return _mine(user, *Item.MADE).annotate(
        likes_n=how_many(Like.objects.all(), "item"),
        collects_n=how_many(Collect.objects.all(), "item"),
    )


def _moments(user: User) -> QuerySet[LiveUpdate]:
    """Those of a finished session share their photos with the creation."""
    same = ItemPhoto.objects.filter(item=OuterRef("session__creation"), image=OuterRef("image"))
    return (
        LiveUpdate.objects.filter(session__owner=user, session__creation__archived_at__isnull=True)
        .select_related("session__creation")
        .annotate(photo_at=Subquery(same.values("position")[:1]))
    )


def _reactions(model: type[Like] | type[Collect]) -> Callable[[User], QuerySet[Any]]:
    """To what they can still see."""
    return lambda user: model.objects.filter(
        user=user, item__in=reachable_creations(user).values("pk")
    ).select_related("item__owner__profile")


def _said(user: User) -> QuerySet[Comment]:
    """What they wrote themselves, about something they can still see."""
    return by_itself(user).filter(author=user, item__in=openable_creations(user).values("pk"))


def _comment_photo(photo: CommentPhoto) -> File:
    called = f"comment-{photo.position + 1}"
    return File(_photo_path(photo.comment.item, called, photo.image), photo.image)


def _tags(item: Item) -> str:
    return " ".join(f"#{tag.name}" for tag in item.tags.all())


def _at(user: User) -> str:
    profile = getattr(user, "profile", None)
    return f"@{profile.handle}" if profile and profile.handle else user.name


_NOT_IN_NAMES = re.compile(r'[\\/:*?"<>|\x00-\x1f\x7f]+')


def _photo_path(item: Item, called: str, file: FieldFile) -> str:
    """Each item has a folder. Two may have the same name: their photos don't."""
    folder = " ".join(_NOT_IN_NAMES.sub(" ", item.name).split())[:60].strip(" .") or "-"
    name = PurePosixPath(file.name or "")
    return f"photos/{folder}/{called}-{name.stem[-6:]}{name.suffix}"


def _photo(photo: ItemPhoto) -> File:
    return File(_photo_path(photo.item, f"{photo.position + 1:03d}", photo.image), photo.image)


def _sound(share: Share) -> File | None:
    """The excerpts others hear. Whole recordings are too large for this: the app gives them
    one by one ("recordings" says which there are)."""
    if not share.file:
        return None
    return File(_photo_path(share.creation, f"sound-{share.pk}", share.file), share.file)


def _moment_photo(update: Any) -> File | None:
    if not update.image:
        return None
    at = update.photo_at
    called = "live" if at is None else f"{at + 1:03d}"
    return File(_photo_path(update.session.creation, called, update.image), update.image)


def _avatar(profile: Profile) -> File | None:
    name = PurePosixPath(profile.avatar.name or "")
    return File(f"profile{name.suffix}", profile.avatar) if profile.avatar else None


TABLES: dict[str, Table] = {
    "profile": Table(
        ("name", "handle", "email", "bio", "country", "language", "added"),
        lambda user: Profile.objects.filter(user=user).select_related("user"),
        lambda row: (
            row.user.name,
            row.handle,
            row.user.email,
            row.bio,
            row.country,
            row.language,
            row.user.date_joined,
        ),
        _avatar,
    ),
    "materials": Table(
        (
            "name",
            "kind",
            "status",
            "left",
            "unit",
            "tags",
            "description",
            "visibility",
            "buy_again",
            "added",
            "id",
        ),
        _materials,
        lambda row: (
            row.name,
            row.kind,
            row.status,
            row.left if row.tracks_stock else None,
            row.unit,
            _tags(row),
            row.description,
            row.visibility,
            row.buy_again,
            row.created_at,
            row.pk,
        ),
    ),
    "designs": Table(
        ("item", "design", "per_unit", "left"),
        lambda user: ItemPart.objects.filter(
            item__owner=user, item__archived_at__isnull=True, is_default=False
        ).select_related("item"),
        lambda row: (row.item.name, row.name, row.per_unit, row.quantity),
    ),
    "purchases": Table(
        (
            "item",
            "date",
            "units",
            "unit_price",
            "currency",
            "place",
            "link",
            "reason",
            "notes",
        ),
        lambda user: Lot.objects.filter(
            item__owner=user, item__archived_at__isnull=True
        ).select_related("item"),
        lambda row: (
            row.item.name,
            row.acquired_on,
            row.units,
            row.unit_price,
            row.currency,
            row.place,
            row.place_url,
            row.reason,
            row.notes,
        ),
    ),
    "creations": Table(
        (
            "name",
            "description",
            "tags",
            "visibility",
            "finished",
            "minutes",
            "likes",
            "collects",
            "added",
            "id",
        ),
        _creations,
        lambda row: (
            row.name,
            row.description,
            _tags(row),
            row.visibility,
            row.published_at,
            row.minutes_spent or None,
            row.likes_n,
            row.collects_n,
            row.created_at,
            row.pk,
        ),
    ),
    "used": Table(
        ("creation", "material", "design", "quantity", "notes", "when"),
        lambda user: (
            Usage.objects.standing()
            .filter(creation__owner=user, creation__archived_at__isnull=True)
            .select_related("creation", "material", "part")
        ),
        lambda row: (
            row.creation.name,
            row.material.name,
            row.part.name if row.part else "",
            row.quantity,
            row.note,
            row.occurred_at,
        ),
    ),
    "stock": Table(
        ("item", "design", "change", "reason", "notes", "when"),
        lambda user: StockMovement.objects.filter(
            part__item__owner=user,
            part__item__archived_at__isnull=True,
            part__item__kind=Item.Kind.CONSUMABLE,
        ).select_related("part__item"),
        lambda row: (
            row.part.item.name,
            row.part.name,
            row.delta,
            row.reason,
            row.note,
            row.occurred_at,
        ),
    ),
    "live": Table(
        ("creation", "began", "ended", "minutes"),
        lambda user: LiveSession.objects.filter(
            owner=user, creation__archived_at__isnull=True
        ).select_related("creation"),
        lambda row: (
            row.creation.name,
            row.started_at,
            row.ended_at,
            None if row.minutes is None else round(row.minutes),
        ),
    ),
    "moments": Table(
        ("creation", "when", "notes", "file", "video_seconds"),
        _moments,
        lambda row: (
            row.session.creation.name,
            row.created_at,
            row.note,
            photo.path if (photo := _moment_photo(row)) else "",
            None if row.video_ms is None else row.video_ms // 1000,
        ),
        lambda row: _moment_photo(row) if row.photo_at is None else None,
    ),
    "collected": Table(
        ("creation", "maker", "when"),
        _reactions(Collect),
        lambda row: (row.item.name, _at(row.item.owner), row.created_at),
    ),
    "liked": Table(
        ("creation", "maker", "when"),
        _reactions(Like),
        lambda row: (row.item.name, _at(row.item.owner), row.created_at),
    ),
    "comments": Table(
        ("creation", "maker", "text", "when"),
        lambda user: _said(user).select_related("item__owner__profile"),
        lambda row: (row.item.name, _at(row.item.owner), row.text, row.created_at),
    ),
    "comment_photos": Table(
        ("creation", "file", "when"),
        lambda user: CommentPhoto.objects.filter(
            comment__in=_said(user).values("pk")
        ).select_related("comment__item"),
        lambda row: (row.comment.item.name, _comment_photo(row).path, row.comment.created_at),
        _comment_photo,
    ),
    "following": Table(
        ("maker", "when"),
        lambda user: Follow.objects.filter(follower=user, followed__is_active=True).select_related(
            "followed__profile"
        ),
        lambda row: (_at(row.followed), row.created_at),
    ),
    "hashtags": Table(
        ("tags", "when"),
        lambda user: TagFollow.objects.filter(user=user),
        lambda row: (f"#{row.name}", row.created_at),
    ),
    "groups": Table(
        ("name", "maker"),
        lambda user: CircleMember.objects.filter(
            circle__owner=user, person__is_active=True
        ).select_related("circle", "person__profile"),
        lambda row: (row.circle.name, _at(row.person)),
    ),
    "chosen_people": Table(
        ("creation", "maker", "when"),
        lambda user: Guest.objects.filter(
            item__owner=user,
            item__archived_at__isnull=True,
            state=Guest.State.IN,
            person__is_active=True,
        ).select_related("item", "person__profile"),
        lambda row: (row.item.name, _at(row.person), row.created_at),
    ),
    "sounds": Table(
        ("creation", "seconds", "file", "when"),
        lambda user: Share.objects.filter(
            owner=user, creation__archived_at__isnull=True
        ).select_related("creation"),
        lambda row: (
            row.creation.name,
            row.ms // 1000,
            sound.path if (sound := _sound(row)) else "",
            row.changed_at,
        ),
        _sound,
    ),
    "recordings": Table(
        ("title", "seconds", "bytes", "recorded"),
        lambda user: Kept.objects.filter(owner=user).defer("levels"),
        lambda row: (
            row.title,
            row.ms // 1000,
            row.size,
            dt.datetime.fromtimestamp(row.began / 1000, dt.UTC),
        ),
    ),
    "videos_in_cloud": Table(
        ("title", "seconds", "bytes", "recorded"),
        lambda user: KeptVideo.objects.filter(owner=user),
        lambda row: (
            row.title,
            row.ms // 1000,
            row.size,
            dt.datetime.fromtimestamp(row.began / 1000, dt.UTC),
        ),
    ),
    # Last, as these take the longest.
    "photos": Table(
        ("item", "caption", "file", "added"),
        lambda user: ItemPhoto.objects.filter(
            item__owner=user, item__archived_at__isnull=True
        ).select_related("item"),
        lambda row: (row.item.name, row.caption, _photo(row).path, row.created_at),
        _photo,
    ),
}


# --------------------------------------------------------------------- part by part ----


def total(user: User) -> int:
    """How many rows there are in all, to tell how far it is."""
    return sum(table.rows(user).count() for table in TABLES.values())


def part(user: User, after: str = "") -> Part:
    """The rows after that place (`next` of the part before; empty for the first)."""
    names = [*TABLES]
    name, _dot, last = after.partition(".") if after else (names[0], "", "")
    table = TABLES.get(name)
    if table is None:
        raise _not_there()
    rows = table.rows(user).order_by("pk")
    if last:
        counted = isinstance(rows.model._meta.pk, BigAutoField)
        try:
            rows = rows.filter(pk__gt=int(last) if counted else uuid.UUID(last))
        except ValueError as error:
            raise _not_there() from error
    found = list(rows[: AT_ONCE + 1])
    more, found = len(found) > AT_ONCE, found[:AT_ONCE]
    following = names[names.index(name) + 1 :]
    return Part(
        table=name,
        columns=table.columns,
        rows=[[_cell(value) for value in table.row(row)] for row in found],
        files=[one for row in found if (one := table.file(row))],
        next=f"{name}.{found[-1].pk}" if more else f"{following[0]}." if following else None,
    )


def _not_there() -> ValidationError:
    return ValidationError({"after": ["No such place."]})


def _cell(value: Any) -> str:
    match value:
        case None:
            return ""
        case bool():
            return "yes" if value else "no"
        case dt.datetime():
            return value.astimezone(dt.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
        case dt.date():
            return value.isoformat()
        case Decimal():
            return f"{value:f}".removesuffix(".00")
    return str(value)
