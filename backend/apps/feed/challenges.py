"""The challenge of the week: one theme for the whole world, from Monday 00:00 UTC."""

import datetime as dt
from collections.abc import Mapping
from typing import Any

from django.db.models import Count, F, Max
from django.db.models.fields.json import KeyTextTransform, KeyTransform
from django.db.models.functions import Coalesce
from django.utils import timezone
from django.utils.translation import get_language

from apps.collection.models import Item
from apps.feed import queries
from apps.feed.models import Challenge, ChallengeWeek
from apps.users.models import User


def monday_of(moment: dt.datetime) -> dt.date:
    day = moment.astimezone(dt.UTC).date()
    return day - dt.timedelta(days=day.weekday())


def begins_at(monday: dt.date) -> dt.datetime:
    return dt.datetime.combine(monday, dt.time(), tzinfo=dt.UTC)


def this_week() -> ChallengeWeek | None:
    """The one of these days. The first time it's asked for, the theme that wasn't there for
    the longest time is taken, and stays for the whole week."""
    monday = monday_of(timezone.now())
    weeks = ChallengeWeek.objects.select_related("challenge")
    if (week := weeks.filter(monday=monday).first()) is not None:
        return week
    theme = (
        Challenge.objects.filter(active=True)
        .annotate(last=Max("weeks__monday"))
        .order_by(F("last").asc(nulls_first=True), "position", "pk")
        .first()
    )
    if theme is None:
        return None
    # Two may ask at the same time: both get the one that was first.
    return weeks.get_or_create(monday=monday, defaults={"challenge": theme})[0]


def said(challenge: Challenge) -> dict[str, str]:
    """Its title and text, in the language of who asks."""
    words: dict[str, dict[str, str]] = challenge.words
    return words.get(get_language() or "en") or words["en"]


def shown(week: ChallengeWeek, viewer: User) -> dict[str, Any]:
    tag, begins = week.challenge.tag, begins_at(week.monday)
    joined = Item.objects.filter(
        owner=viewer,
        tags__name=tag,
        visibility=Item.Visibility.PUBLIC,
        published_at__gte=begins,
        archived_at__isnull=True,
    )
    counted = (
        queries.feed(viewer)
        .filter(tags__name=tag, published_at__gte=begins)
        .aggregate(people=Count("owner", distinct=True), posts=Count("pk", distinct=True))
    )
    return {
        "tag": tag,
        **said(week.challenge),
        "ends_at": begins + dt.timedelta(days=7),
        "joined": joined.exists(),
        **counted,
    }


def by_week() -> dict[dt.date, tuple[str, str]]:
    """Of every week the hashtag, and the title in the language of who asks: only those, as
    the words of a challenge are there in all languages."""
    title = [
        KeyTextTransform("title", KeyTransform(language, "challenge__words"))
        for language in (get_language() or "en", "en")
    ]
    weeks = ChallengeWeek.objects.annotate(title=Coalesce(*title))
    return {
        monday: (tag, title)
        for monday, tag, title in weeks.values_list("monday", "challenge__tag", "title")
    }


def joined_with(item: Item, weeks: Mapping[dt.date, tuple[str, str]]) -> str | None:
    """The title of the challenge it took part in: shared in that week, with its hashtag."""
    if item.published_at is None:
        return None
    tag, title = weeks.get(monday_of(item.published_at), ("", ""))
    return title if any(one.name == tag for one in item.tags.all()) else None
