"""Pages of a journal that others can see: each is an item in the feed, so everything people
do with a creation (like, collect, stickers, report, share) works for it as well. It's never
among its owner's creations, and holds one picture: the page."""

from collections.abc import Callable

from django.core.files.storage import default_storage
from django.db import transaction
from django.utils import timezone

from apps.activity import services as activity
from apps.activity.models import Activity
from apps.collection.models import Item, ItemPhoto
from apps.collection.services import set_tags
from apps.journal.models import Picture, Post
from apps.modules.registry import Module
from apps.users.models import User

type Count = Callable[[], int]  # the next revision of the journal

# The app names a picture of a page `shown_<page>_<what's on it>`, and a small one with this.
SHOWN, SMALL = "shown_", "_s"
UNNAMED = "Digital journal"


def show(post: Post, count: Count) -> None:
    """Makes the item what `post` says. A page that was never public has none, and one whose
    picture is still on its way gets it later (`arrived`)."""
    item, photo = post.creation, _photo(post)
    new = item is None
    if item is None:
        if not (post.public and post.shown_as and photo):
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
    if photo:
        _put(item, *photo)
        _throw_away(post, count, but=post.photo)
    if new:
        Post.objects.filter(pk=post.pk).update(creation=item)
        post.creation = item
        activity.record(post.owner, Activity.Type.PUBLISHED, item, occurred_at=item.published_at)


def arrived(owner: User, name: str, count: Count) -> None:
    """A picture is here: perhaps a page was waiting for it."""
    if name.startswith(SHOWN):
        names = {name, name.removesuffix(SMALL)}
        for post in Post.objects.filter(owner=owner, photo__in=names, removed_at=None):
            show(post, count)


def take_back(post: Post, count: Count) -> None:
    """The page was torn out: nothing of it is left to see."""
    if item := post.creation:
        item.archived_at = timezone.now()
        item.save(update_fields=["archived_at", "updated_at"])
        _drop_photos(item)
    _throw_away(post, count)


def _photo(post: Post) -> tuple[Picture, Picture] | None:
    if not post.photo.startswith(SHOWN):
        return None
    here = {
        one.key: one
        for one in Picture.objects.filter(
            owner=post.owner, key__in=[post.photo, post.photo + SMALL], removed_at=None
        )
    }
    large, small = here.get(post.photo), here.get(post.photo + SMALL)
    return (large, small) if large and small else None


def _put(item: Item, large: Picture, small: Picture) -> None:
    """The files stay those of the journal; the photo only points to them."""
    if item.photos.filter(image=large.file.name).exists():
        return
    _drop_photos(item)
    ItemPhoto.objects.create(
        item=item,
        image=large.file.name,
        thumbnail=small.file.name,
        aspect_ratio=large.width / large.height,
    )


def _drop_photos(item: Item) -> None:
    for photo in item.photos.all():
        names = {photo.image.name, photo.thumbnail.name} - {"", None}
        photo.delete()
        # From before pages were shown by themselves: files of its own.
        _delete(names - set(Picture.objects.filter(file__in=names).values_list("file", flat=True)))


def _throw_away(post: Post, count: Count, but: str | None = None) -> None:
    """The pictures of the page as it was before."""
    old = Picture.objects.filter(
        owner=post.owner, key__startswith=f"{SHOWN}{post.key}_", removed_at=None
    )
    for picture in old.exclude(key__in=[but, f"{but}{SMALL}"]):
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
