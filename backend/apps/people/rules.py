"""
Who may see something that isn't for everyone: the one place that says so.

`Item.visibility` is one of five: nobody else, chosen people, followers, whoever has the
link, everyone. Queries ask with a `Q` from here; what they're about can be an item itself or
something that has one (`item` and `owner`: the names of those fields).
"""

from typing import Any

from django.db.models import Q, QuerySet

from apps.collection.models import Item
from apps.feed.models import Follow
from apps.people.models import Guest
from apps.users.models import User

_V = Item.Visibility


def _about(item: str, value: Any, lookup: str = "") -> Q:
    return Q(**{f"{item}__visibility{lookup}" if item else f"visibility{lookup}": value})


def _closed_to_others(viewer: User, item: str, owner: str) -> Q:
    """For followers or chosen people, and `viewer` is one of them, or made it."""
    follows = Follow.objects.filter(follower=viewer).values("followed")
    let_in = Guest.objects.filter(person=viewer, state=Guest.State.IN).values("item")
    return (
        (_about(item, _V.FOLLOWERS) & Q(**{f"{owner}__in": follows}))
        | (_about(item, _V.SELECTED) & Q(**{f"{item or 'pk'}__in": let_in}))
        | (_about(item, Item.CLOSED, "__in") & Q(**{owner: viewer}))
    )


def open_to(viewer: User, *, item: str = "", owner: str = "owner") -> Q:
    """What `viewer` sees when they come to it, also by a link."""
    return _about(item, Item.OPEN, "__in") | _closed_to_others(viewer, item, owner)


def shown_to(viewer: User, *, item: str = "", owner: str = "owner") -> Q:
    """What they find in a list: not what only its link leads to."""
    return _about(item, _V.PUBLIC) | _closed_to_others(viewer, item, owner)


def may_see(item: Item, people: QuerySet[User]) -> QuerySet[User]:
    """Those of them `item` is for, whoever made it always."""
    if item.visibility in Item.OPEN:
        return people
    theirs = Q(pk=item.owner_id)
    if item.visibility == _V.FOLLOWERS:
        theirs |= Q(pk__in=Follow.objects.filter(followed=item.owner_id).values("follower"))
    elif item.visibility == _V.SELECTED:
        theirs |= Q(pk__in=_let_in(item))
    return people.filter(theirs)


def to_tell(item: Item) -> QuerySet[User]:
    """Who hears that it's there: nobody of what only has a link, or is for nobody else."""
    people = User.objects.filter(is_active=True)
    if item.visibility == _V.SELECTED:
        return people.filter(pk__in=_let_in(item))
    if item.visibility in (_V.PUBLIC, _V.FOLLOWERS):
        return people.filter(following__followed=item.owner_id)
    return people.none()


def _let_in(item: Item) -> QuerySet[Guest, Any]:
    return Guest.objects.filter(item=item, state=Guest.State.IN).values("person")
