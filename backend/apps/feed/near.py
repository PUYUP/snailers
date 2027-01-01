"""What's shown first to whom.

Newest first alone would bury what's made around someone under what the rest of the world makes.
So a thing counts as newer than it is: by days, when it's from their own country, from somebody
they follow or with a hashtag they follow; by one day, when it's in their language. When nothing
of that is new, what's new elsewhere comes up by itself, so there's always something to see."""

import datetime as dt

from django.db.models import Case, Q, Value, When

from apps.feed import queries
from apps.users.models import Profile, User

NEAR = dt.timedelta(days=3)
SAME_LANGUAGE = dt.timedelta(days=1)


def ahead(viewer: User, *, who: str, item: str) -> Case:
    """By how much something counts as newer for this viewer. `who` made it, about which `item`:
    the names of those fields."""
    here = Profile.of(viewer)
    near = Q(**{who: viewer})
    if here.country:  # before the hashtags, which take longer to look at
        near |= Q(**{f"{who}__profile__country": here.country})
    near |= queries.followed_by(viewer, who=who, item=item)
    cases = [When(near, then=Value(NEAR))]
    if here.language:
        same = Q(**{f"{who}__profile__language": here.language})
        cases.append(When(same, then=Value(SAME_LANGUAGE)))
    return Case(*cases, default=Value(dt.timedelta(0)))
