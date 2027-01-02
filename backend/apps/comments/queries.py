"""Who sees which comments, and what's shown with each."""

from collections.abc import Iterable, Sequence
from typing import Any

from django.db.models import Exists, F, OuterRef, Q, QuerySet
from django.db.models.functions import Coalesce

from apps.collection.models import Item
from apps.collection.queries import first_of_each, how_many
from apps.comments.models import Comment, CommentLike
from apps.feed.models import Block, Follow, Report
from apps.people import rules
from apps.users.models import User, WhoComments

FIRST_REPLIES = 2  # of each comment in a list
MOST_PEOPLE = 8  # to choose from after typing an @

_FOR_ALL = Q(hidden_at__isnull=True, covered=False)


def _there(viewer: User) -> QuerySet[Comment]:
    """Nothing that was taken down or reported by the viewer; nothing by someone who was
    suspended, whom they blocked or who blocked them."""
    return (
        Comment.objects.filter(
            Q(author__isnull=True) | Q(author__is_active=True), taken_down_at__isnull=True
        )
        .exclude(author__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(author__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .exclude(pk__in=Report.objects.filter(user=viewer, comment__isnull=False).values("comment"))
    )


def seen_by(viewer: User) -> QuerySet[Comment]:
    """What the viewer finds under a creation. What its maker hid is still there for whoever
    wrote it, who isn't told; and what's under it for the maker, who gets there from the list
    of what's hidden. An empty place is only there for what's under it."""
    shown = _there(viewer).filter(
        _FOR_ALL | Q(author=viewer) | Q(item__owner=viewer, hidden_at__isnull=True)
    )
    return shown.filter(
        Q(deleted_at__isnull=True) | Exists(shown.filter(parent=OuterRef("pk")).order_by())
    )


def by_itself(viewer: User) -> QuerySet[Comment]:
    """One the viewer opens or does something with: the maker also what they hid."""
    return _there(viewer).filter(_FOR_ALL | Q(author=viewer) | Q(item__owner=viewer))


def hidden_on(item: Item, viewer: User) -> QuerySet[Comment]:
    return _there(viewer).filter(item=item, hidden_at__isnull=False)


def how_many_on_item(viewer: User) -> Coalesce:
    """For a list of items: how many comments the viewer finds under each, without the
    replies to those."""
    return how_many(seen_by(viewer).filter(parent__isnull=True), "item")


def for_reading(comments: QuerySet[Comment], viewer: User) -> QuerySet[Comment]:
    """With all that's shown of each, in a fixed number of queries."""
    return (
        comments.select_related("author__profile")
        .prefetch_related("photos")
        .annotate(
            maker=F("item__owner"),
            like_count=how_many(CommentLike.objects.all(), "comment"),
            liked=Exists(CommentLike.objects.filter(comment=OuterRef("pk"), user=viewer)),
            reply_count=how_many(seen_by(viewer), "parent"),
        )
    )


def first_replies(comments: Sequence[Comment], viewer: User) -> list[Comment]:
    """The oldest few under each. Looked for first and then read: what's shown of a comment
    isn't worked out for hundreds of replies nobody sees yet."""
    under = seen_by(viewer).filter(parent__in=[one.pk for one in comments])
    few = first_of_each(under, "parent", ("created_at", "pk"), FIRST_REPLIES)
    found = list(few.values_list("pk", flat=True))
    if not found:
        return []
    return list(for_reading(Comment.objects.filter(pk__in=found), viewer).order_by("created_at"))


def above(comment: Comment, viewer: User) -> list[Comment]:
    """What it's a reply to, and what that is one to, from the top."""
    if not comment.path:
        return []
    found = {
        one.pk: one for one in for_reading(by_itself(viewer), viewer).filter(pk__in=comment.path)
    }
    return [found[pk] for pk in comment.path if pk in found]


# ------------------------------------------------------------------------ who may ----


def who_comments(item: Item) -> str:
    """As the maker chose for this one or, if they didn't, for all of theirs."""
    profile = getattr(item.owner, "profile", None)
    return item.who_comments or (profile.who_comments if profile else WhoComments.EVERYONE)


def follows(viewer: User) -> dict[str, Any]:
    """To annotate items with, for `can_comment`."""
    return {
        "i_follow": Exists(Follow.objects.filter(follower=viewer, followed=OuterRef("owner"))),
        "follows_me": Exists(Follow.objects.filter(follower=OuterRef("owner"), followed=viewer)),
    }


def can_comment(viewer: User, item: Any) -> bool:
    """`item`: annotated with `follows`."""
    if item.owner_id == viewer.pk:
        return True
    return {
        WhoComments.EVERYONE.value: True,
        WhoComments.FOLLOWERS.value: item.i_follow,
        WhoComments.FOLLOWING.value: item.follows_me,
    }.get(who_comments(item), False)


# ---------------------------------------------------------------------- to mention ----


def reachable_people(viewer: User) -> QuerySet[User]:
    """With a handle, and not blocked either way."""
    return (
        User.objects.filter(is_active=True, profile__handle__isnull=False)
        .exclude(pk__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(pk__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .select_related("profile")
    )


def people_to_mention(viewer: User, item: Item, begins: str = "") -> list[User]:
    """Whose handle or name begins with that: first those who are in the conversation, then
    those the viewer follows, then anyone. Without a beginning only the first two."""
    others = rules.may_see(item, reachable_people(viewer).exclude(pk=viewer.pk))
    handle = Q(profile__handle__startswith=begins)
    either = handle | Q(name__istartswith=begins) | Q(name__icontains=f" {begins}")
    talking = seen_by(viewer).filter(item=item, author__isnull=False).values("author")
    followed = Follow.objects.filter(follower=viewer).values("followed")
    ways: Iterable[QuerySet[User]] = (
        others.filter(either, Q(pk=item.owner_id)),
        others.filter(either, pk__in=talking),
        others.filter(either, pk__in=followed),
        *([others.filter(handle)] if begins else []),
    )
    found: dict[Any, User] = {}
    for people in ways:
        if len(found) >= MOST_PEOPLE:
            break
        for one in people.order_by("profile__handle")[: MOST_PEOPLE + len(found)]:
            found.setdefault(one.pk, one)
    return list(found.values())[:MOST_PEOPLE]
