"""Pages of a journal that others can see: each is an item in the feed, so everything people
do with a creation (like, collect, stickers, report, share) works for it as well. It's never
among its owner's creations, and its photos are the pages of the post, nothing else."""

from collections.abc import Callable, Iterable
from typing import Any

from django.core.files.storage import default_storage
from django.db import transaction
from django.db.models import Sum
from django.http import HttpRequest
from django.utils import timezone

from apps.activity import services as activity
from apps.activity.models import Activity
from apps.collection.models import Item, ItemPhoto
from apps.collection.services import set_tags
from apps.core.media import signed_url
from apps.journal.models import Picture, Post, Recording
from apps.modules.registry import Module
from apps.users.models import User

type Count = Callable[[], int]  # the next revision of the journal

# The app names the picture of a page `shown_<first page of the post>_<what's on it>`, a small
# one with `_s` behind it, the stages of its making with `_m`, and what it was made with `_u`.
SHOWN, SMALL, MAKING, USED = "shown_", "_s", "_m", "_u"
UNNAMED = "Digital journal"


def show(post: Post, count: Count) -> None:
    """Makes the item what `post` says. A page that was never public has none, and one whose
    picture is still on its way gets it later (`arrived`)."""
    item, photos = post.creation, _photos(post)
    new = item is None
    if item is None:
        if not (post.public and post.shown_as and photos):
            return
        if Item.objects.filter(pk=post.shown_as).exists():
            return  # not one the app made for this page
        item = Item(
            id=post.shown_as,
            owner=post.owner,
            module=Module.JOURNALING,
            kind=Item.Kind.PAGE,
            published_at=timezone.now(),
        )
    item.visibility = Item.Visibility.PUBLIC if post.public else Item.Visibility.PRIVATE
    item.description = post.words
    # Not the name of the book: that's nobody else's business.
    item.name = (post.words.strip().splitlines() or [UNNAMED])[0][:80].strip() or UNNAMED
    item.archived_at = None
    item.save()
    set_tags(item, post.tags)
    if photos:
        _put(item, photos)
        _throw_away(post, count, but=_pictures(post).keys())
    if new:
        Post.objects.filter(pk=post.pk).update(creation=item)
        post.creation = item
        activity.record(post.owner, Activity.Type.PUBLISHED, item, occurred_at=item.published_at)


def arrived(owner: User, name: str, count: Count) -> None:
    """A picture is here: perhaps a page was waiting for it."""
    if name.startswith(SHOWN):
        bare = name.removeprefix(SHOWN)
        for ending in (SMALL, MAKING, USED):
            bare = bare.removesuffix(ending)
        page = bare.rpartition("_")[0]
        for post in Post.objects.filter(owner=owner, key=page, removed_at=None):
            show(post, count)


def take_back(post: Post, count: Count) -> None:
    """The page was torn out: nothing of it is left to see."""
    if item := post.creation:
        item.archived_at = timezone.now()
        item.save(update_fields=["archived_at", "updated_at"])
        _drop_photos(item)
    _throw_away(post, count)


def names_of(post: Post) -> list[str]:
    """What the pictures of its pages are called, in their order; none while one isn't made."""
    names = [post.photo, *(one.get("photo", "") for one in post.more)]
    return names if all(name.startswith(SHOWN) for name in names) else []


def _pictures(post: Post) -> dict[str, Picture]:
    """All that belong to it, by their names."""
    names = names_of(post)
    wanted = names + [name + SMALL for name in names]
    if post.making:
        wanted += [name + MAKING for name in names]
    if post.used and not post.unlisted:
        wanted += [name + USED for name in names]
    return {
        one.key: one
        for one in Picture.objects.filter(owner=post.owner, key__in=wanted, removed_at=None)
    }


def _photos(post: Post) -> list[tuple[Picture, Picture]]:
    """Large and small, of each page; none as long as one is still on its way."""
    names, here = names_of(post), _pictures(post)
    if not all(name in here and name + SMALL in here for name in names):
        return []
    return [(here[name], here[name + SMALL]) for name in names]


def pages_of(item: Item, request: HttpRequest | None = None) -> list[dict[str, Any]]:
    """What can be done with each page of a post, in the order of its photos: see how it was
    made and with what, and set out a page like it."""
    post = Post.objects.filter(creation=item, removed_at=None).select_related("owner").first()
    if post is None:
        return []
    names, here = names_of(post), _pictures(post)
    shown = list(item.photos.values_list("image", flat=True))
    if shown != [here[name].file.name for name in names if name in here]:
        return []  # what's shown is still as it was before
    layouts = [*post.layouts, *([None] * len(names))]
    used = [] if post.unlisted else post.used
    used = [*used, *([None] * len(names))]
    recorded = _recorded(post)
    keys = [post.key, *(one["page"] for one in post.more)]
    spent = {} if post.unlisted else _spent(post, keys)
    return [
        {
            "recorded": at < len(recorded) and recorded[at],
            "minutes": round(spent.get(keys[at], 0) / 60) if at < len(keys) else 0,
            "making": signed_url(making.file, request)
            if (making := here.get(name + MAKING))
            else None,
            "layout": layouts[at] or {},
            "used": [{"amount": None, **row} for row in used[at] or []],
            "swatches": signed_url(swatches.file, request)
            if used[at] and (swatches := here.get(name + USED))
            else None,
        }
        for at, name in enumerate(names)
    ]


def _spent(post: Post, pages: list[str]) -> dict[str, int]:
    """The seconds someone was at each of them."""
    pieces = Recording.objects.filter(owner=post.owner, page__in=pages).order_by()
    return dict(pieces.values("page").annotate(all=Sum("seconds")).values_list("page", "all"))


def _recorded(post: Post) -> list[bool]:
    """Whether there's a recording of each page that others can see."""
    pages = [post.key, *(one["page"] for one in post.more)]
    if not post.making:
        return [False] * len(pages)
    mine = Recording.objects.filter(owner=post.owner, page__in=pages)
    here = set(mine.order_by().values_list("page", flat=True).distinct())
    return [page in here for page in pages]


def _put(item: Item, photos: list[tuple[Picture, Picture]]) -> None:
    """The files stay those of the journal; the photos only point to them."""
    now = [large.file.name for large, _ in photos]
    if list(item.photos.values_list("image", flat=True)) == now:
        return
    _drop_photos(item)
    for at, (large, small) in enumerate(photos):
        ItemPhoto.objects.create(
            item=item,
            image=large.file.name,
            thumbnail=small.file.name,
            aspect_ratio=large.width / large.height,
            position=at,
        )


def _drop_photos(item: Item) -> None:
    for photo in item.photos.all():
        names = {photo.image.name, photo.thumbnail.name} - {"", None}
        photo.delete()
        # From before pages were shown by themselves: files of its own.
        _delete(names - set(Picture.objects.filter(file__in=names).values_list("file", flat=True)))


def _throw_away(post: Post, count: Count, but: Iterable[str] = ()) -> None:
    """The pictures of its pages as they were before."""
    old = Picture.objects.filter(
        owner=post.owner, key__startswith=f"{SHOWN}{post.key}_", removed_at=None
    )
    for picture in old.exclude(key__in=list(but)):
        _delete({picture.file.name})
        picture.removed_at, picture.revision = timezone.now(), count()
        picture.save(update_fields=["removed_at", "revision", "updated_at"])


def _delete(names: set[str | None]) -> None:
    def delete() -> None:
        for name in names:
            if name:
                default_storage.delete(name)

    if names:
        transaction.on_commit(delete)
