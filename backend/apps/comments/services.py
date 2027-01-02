"""Saying something about a creation, answering, and what its maker and moderators do with it:
each write and the notifications it sends, in one transaction."""

import datetime as dt
import re
import uuid
from collections.abc import Iterable, Sequence

from django.db import transaction
from django.db.models import Exists, OuterRef, Q
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import NotFound, PermissionDenied, ValidationError

from apps.collection.models import Item
from apps.collection.sharing import is_finished
from apps.comments import queries
from apps.comments.models import Comment, CommentLike, CommentPhoto
from apps.core.api.errors import AlreadyThere
from apps.core.media import forget_files
from apps.core.uploads import StoredPhoto, claimed_together
from apps.feed.models import Hide
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.people import rules
from apps.users.models import User

LONGEST = 500  # characters
MOST_PHOTOS = 4
MOST_MENTIONS = 10  # people told about one comment
EDIT_FOR = dt.timedelta(minutes=15)
DEEPEST = 60  # what's a reply to something this deep goes next to it instead of under it

_MANY_LINES = re.compile(r"\n{3,}")
_TURNS_AROUND = re.compile(r"[\u202a-\u202e\u2066-\u2069]")  # writes what follows backwards
_HANDLE = re.compile(r"(?<![\w@./-])@([a-z0-9][a-z0-9_.]{1,28}[a-z0-9])", re.IGNORECASE)


# -------------------------------------------------------------------------- saying ----


def say(
    author: User,
    item: Item,
    *,
    text: str = "",
    parent: uuid.UUID | None = None,
    photos: Sequence[str] = (),
    id: uuid.UUID | None = None,
) -> Comment:
    """Under `item`, or as a reply under `parent`. `photos`: tokens of uploads that are done.
    With the `id` of one of theirs that's there already it's the same one sent again."""
    if id is not None and (there := Comment.objects.filter(pk=id).first()):
        if there.author_id == author.pk and there.item_id == item.pk:
            return there
        raise AlreadyThere()
    text = _tidy(text)
    if not text and not photos:
        raise ValidationError(_("Write something or add a photo."))
    # Before anything is locked: the storage takes its time.
    with claimed_together(author, photos, "comments") as stored:
        return _say(author, item, text, parent, stored, id or uuid.uuid7())


@transaction.atomic
def _say(
    author: User,
    item: Item,
    text: str,
    parent: uuid.UUID | None,
    photos: list[StoredPhoto],
    id: uuid.UUID,
) -> Comment:
    to = _answered(author, item, parent) if parent else None
    # Under what it answers, unless that's as deep as it gets.
    beside = to is not None and len(to.path) >= DEEPEST
    path = [] if to is None else to.path if beside else [*to.path, to.pk]
    mentioned = _people_in(text, author)
    comment = Comment.objects.create(
        id=id,
        item=item,
        author=author,
        parent_id=path[-1] if path else None,
        path=path,
        text=text,
        mentions=[person.profile.handle or "" for person in mentioned],
        covered=to is not None and (to.covered or to.hidden_at is not None),
        rank=_rank(_worth(0, 0, by_maker=author.pk == item.owner_id), timezone.now()),
    )
    CommentPhoto.objects.bulk_create(
        CommentPhoto(
            comment=comment,
            image=photo.image,
            thumbnail=photo.thumbnail,
            aspect_ratio=photo.aspect_ratio,
            position=position,
        )
        for position, photo in enumerate(photos)
    )
    if comment.parent_id:
        _rank_again(comment.parent_id)
    _tell(comment, item, author, to, mentioned)
    return comment


def _tidy(text: str) -> str:
    text = _TURNS_AROUND.sub("", text.replace("\r\n", "\n").replace("\r", "\n"))
    text = _MANY_LINES.sub("\n\n", text).strip()
    if not any(letter.isprintable() and not letter.isspace() for letter in text):
        return ""
    if len(text) > LONGEST:
        raise ValidationError(
            {"text": [_("A comment can have %(most)s characters.") % {"most": LONGEST}]}
        )
    return text


def _one_at_a_time(*items: uuid.UUID) -> None:
    """What changes the conversation about an item waits for whoever is at it."""
    locked = Item.objects.select_for_update(no_key=True, of=("self",)).filter(pk__in=items)
    list(locked.order_by("pk").values_list("pk"))


def _answered(author: User, item: Item, parent: uuid.UUID) -> Comment:
    _one_at_a_time(item.pk)  # or it could be gone the next moment
    those = queries.by_itself(author).filter(item=item, deleted_at__isnull=True)
    to = those.select_related("author").filter(pk=parent).first()
    if to is None:
        raise NotFound(_("This comment isn't there any more."))
    return to


def _people_in(text: str, author: User) -> list[User]:
    """Whoever is mentioned in it and can be, in that order."""
    handles = [*dict.fromkeys(handle.lower() for handle in _HANDLE.findall(text))][:MOST_MENTIONS]
    if not handles:
        return []
    found = queries.reachable_people(author).filter(profile__handle__in=handles)
    return sorted(found, key=lambda person: handles.index(person.profile.handle or ""))


def _tell(
    comment: Comment, item: Item, author: User, to: Comment | None, mentioned: Iterable[User]
) -> None:
    """Whom it answers, or whose creation it's about; and who is mentioned. Each of them once."""
    if comment.covered:
        return
    told = {author.pk}
    if to is not None and to.author is not None and to.author.pk not in told:
        told.add(to.author.pk)
        notifications.notify(
            to.author, Notification.Type.REPLIED, actor=author, item=item, comment=comment
        )
    if to is None and item.owner_id not in told:
        told.add(item.owner_id)
        notifications.notify(
            item.owner, Notification.Type.COMMENTED, actor=author, item=item, comment=comment
        )
    others = [person for person in mentioned if person.pk not in told]
    if others and is_finished(item):
        # Nor about something that isn't for them.
        mine = User.objects.filter(pk__in=[person.pk for person in others])
        among = set(rules.may_see(item, mine).values_list("pk", flat=True))
        others = [person for person in others if person.pk in among]
        # Not about something they don't want to see.
        away = set(Hide.objects.filter(item=item, user__in=others).values_list("user", flat=True))
        notifications.notify_many(
            [person for person in others if person.pk not in away],
            Notification.Type.MENTIONED,
            actor=author,
            item=item,
            comment=comment,
        )


# ---------------------------------------------------------------------- one's own ----


@transaction.atomic
def edit(comment: Comment, text: str, *, occurred_at: dt.datetime | None = None) -> None:
    """`occurred_at`: when they changed it, for what is told only now."""
    at = occurred_at or timezone.now()
    if comment.deleted_at or at > comment.created_at + EDIT_FOR:
        raise ValidationError(
            _("A comment can be changed for %(minutes)s minutes.")
            % {"minutes": round(EDIT_FOR.total_seconds() / 60)}
        )
    text = _tidy(text)
    if not text and not comment.photos.exists():
        raise ValidationError(_("Write something or add a photo."))
    if text == comment.text or comment.author is None:
        return
    comment.text = text
    comment.mentions = [person.profile.handle or "" for person in _people_in(text, comment.author)]
    comment.edited_at = at
    comment.save(update_fields=["text", "mentions", "edited_at"])


@transaction.atomic
def take_back(comment: Comment) -> None:
    """Gone, with its photos and likes. If there are replies to it, its place stays."""
    _one_at_a_time(comment.item_id)
    _empty(Comment.objects.filter(pk=comment.pk))
    _sweep([comment.item_id])
    if comment.parent_id:
        _rank_again(comment.parent_id)


def _empty(comments: Iterable[Comment]) -> None:
    """Nothing left of these but their places."""
    those = [comment.pk for comment in comments]
    photos = CommentPhoto.objects.filter(comment__in=those)
    forget_files(name for pair in photos.values_list("image", "thumbnail") for name in pair)
    photos.delete()
    CommentLike.objects.filter(comment__in=those).delete()
    Notification.objects.filter(comment__in=those).delete()
    Comment.objects.filter(pk__in=those).update(
        author=None, text="", mentions=[], deleted_at=timezone.now(), pinned_at=None
    )


def _sweep(items: Iterable[uuid.UUID]) -> None:
    """The empty places with nothing under them go, and then those that were only there for
    these."""
    under = Comment.objects.filter(parent=OuterRef("pk")).order_by()
    empty = Comment.objects.filter(~Exists(under), item__in=items, deleted_at__isnull=False)
    while found := list(empty.values_list("pk", flat=True)):
        Comment.objects.filter(pk__in=found).delete()


@transaction.atomic
def like(user: User, comment: Comment, *, on: bool) -> None:
    """Idempotent either way."""
    if on:
        changed = CommentLike.objects.get_or_create(user=user, comment=comment)[1]
    else:
        changed = CommentLike.objects.filter(user=user, comment=comment).delete()[0] > 0
    if not changed or comment.author is None:
        return
    _rank_again(comment.pk)
    if on:
        notifications.notify(
            comment.author,
            Notification.Type.COMMENT_LIKED,
            actor=user,
            item=comment.item,
            comment=comment,
        )
    else:
        notifications.withdraw(
            comment.author,
            Notification.Type.COMMENT_LIKED,
            actor=user,
            item=comment.item,
            comment=comment,
        )


# ---------------------------------------------------------------------- the maker ----


def _only_the_maker(user: User, comment: Comment) -> None:
    if comment.item.owner_id != user.pk:
        raise PermissionDenied()


@transaction.atomic
def hide(maker: User, comment: Comment, *, on: bool) -> None:
    """For everyone but the maker and whoever wrote it, with all there is under it. Nobody
    is told."""
    _only_the_maker(maker, comment)
    if comment.author_id == maker.pk:
        raise ValidationError(_("This one is yours: delete it instead."))
    _one_at_a_time(comment.item_id)
    Comment.objects.filter(pk=comment.pk).update(
        hidden_at=timezone.now() if on else None, pinned_at=None
    )
    if on:
        # Somebody it was a reply to, or who's mentioned, wouldn't find it.
        Notification.objects.filter(
            comment=comment,
            type__in=(Notification.Type.REPLIED, Notification.Type.MENTIONED),
            read_at__isnull=True,
        ).delete()
    _cover(comment)
    _rank_again(comment.pk, comment.parent_id)


@transaction.atomic
def pin(maker: User, comment: Comment, *, on: bool) -> None:
    """One at a time, above all others."""
    _only_the_maker(maker, comment)
    if comment.parent_id or comment.deleted_at or comment.hidden_at:
        raise ValidationError(_("This comment can't be pinned."))
    _one_at_a_time(comment.item_id)
    before = Comment.objects.filter(item=comment.item_id, pinned_at__isnull=False)
    changed = [*before.values_list("pk", flat=True), comment.pk]
    before.update(pinned_at=None)
    if on:
        Comment.objects.filter(pk=comment.pk).update(pinned_at=timezone.now())
    _rank_again(*changed)


def choose_who(item: Item, who: str) -> None:
    """Who may comment on it from now on. What's there stays."""
    item.who_comments = who
    item.save(update_fields=["who_comments", "updated_at"])


def _cover(comment: Comment) -> None:
    """What's under something hidden is out of sight as well, until nothing above it is
    hidden or taken down any more."""
    all_of_them = Comment.objects.filter(item=comment.item_id)
    away = all_of_them.filter(Q(hidden_at__isnull=False) | Q(taken_down_at__isnull=False))
    under_those = Q(path__overlap=list(away.values_list("pk", flat=True)))
    below = all_of_them.filter(path__contains=[comment.pk])
    below.filter(under_those, covered=False).update(covered=True)
    below.filter(covered=True).exclude(under_those).update(covered=False)


# --------------------------------------------------------------------- moderators ----


@transaction.atomic
def take_down(comment: Comment, *, reason: str = "") -> None:
    """Nobody sees it any more, nor what's under it. Whoever wrote it hears why."""
    if comment.taken_down_at is not None:
        return
    _one_at_a_time(comment.item_id)
    Comment.objects.filter(pk=comment.pk).update(taken_down_at=timezone.now(), pinned_at=None)
    Notification.objects.filter(comment=comment).delete()
    _cover(comment)
    _rank_again(comment.pk, comment.parent_id)
    if comment.author is not None:
        notifications.notify(
            comment.author,
            Notification.Type.TAKEN_DOWN,
            item=comment.item,
            comment=comment,
            payload={"reason": reason},
        )


@transaction.atomic
def put_back(comment: Comment) -> None:
    """It was taken down by mistake."""
    _one_at_a_time(comment.item_id)
    Comment.objects.filter(pk=comment.pk).update(taken_down_at=None)
    Notification.objects.filter(comment=comment, type=Notification.Type.TAKEN_DOWN).delete()
    _cover(comment)
    _rank_again(comment.pk, comment.parent_id)


# ------------------------------------------------------------------------- goodbye ----


@transaction.atomic
def leave(user: User) -> None:
    """Their account goes: all that was said about what's theirs, and all they said."""
    here = Comment.objects.filter(item__owner=user)
    photos = CommentPhoto.objects.filter(comment__item__owner=user)
    forget_files(name for pair in photos.values_list("image", "thumbnail") for name in pair)
    here.delete()
    theirs = Comment.objects.filter(author=user)
    items = [*theirs.order_by().values_list("item", flat=True).distinct()]
    _one_at_a_time(*items)
    _empty(theirs)
    _sweep(items)


# --------------------------------------------------------------------- best first ----

_A_PIN = 10**18
_A_POINT = 10**10  # more than the seconds since 1970
_MOST_POINTS = 10**7


def _worth(likes: int, replies: int, *, by_maker: bool) -> int:
    return likes + 2 * replies + (3 if by_maker else 0)


def _rank(points: int, at: dt.datetime, *, pinned: bool = False) -> int:
    """Of two that are as good, the newer one comes first."""
    return pinned * _A_PIN + min(points, _MOST_POINTS) * _A_POINT + int(at.timestamp())


def _rank_again(*comments: uuid.UUID | None) -> None:
    """Counted anew each time, by one at a time: nothing is missed when many like it at once."""
    ids = [pk for pk in comments if pk]
    locked = Comment.objects.select_for_update(no_key=True, of=("self",)).filter(pk__in=ids)
    for comment in locked.select_related("item").order_by("pk"):
        points = _worth(
            comment.likes.count(),
            comment.replies.filter(
                deleted_at__isnull=True, hidden_at__isnull=True, taken_down_at__isnull=True
            ).count(),
            by_maker=comment.author_id is not None and comment.author_id == comment.item.owner_id,
        )
        rank = _rank(points, comment.created_at, pinned=comment.pinned_at is not None)
        if rank != comment.rank:
            Comment.objects.filter(pk=comment.pk).update(rank=rank)
