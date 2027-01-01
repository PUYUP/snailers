"""In which country people are and what they speak, from what their phone tells of itself: to
show what's made around them first (`apps.feed.near`). Never the city, and nobody else sees it.
"""

from functools import lru_cache
from importlib.resources import files

from apps.users.models import Profile, User


@lru_cache(maxsize=1)
def _countries() -> dict[str, str]:
    """By the name of the time zone. Phones still say some of the old names, like Asia/Calcutta."""
    zones = files("tzdata.zoneinfo")
    countries = {}
    for line in zones.joinpath("zone.tab").read_text().splitlines():
        if not line.startswith("#"):
            country, _where, zone, *_more = line.split("\t")
            countries[zone] = country
    for line in zones.joinpath("tzdata.zi").read_text().splitlines():
        match line.split():
            case ["L", now, before] if now in countries:
                countries.setdefault(before, countries[now])
    return countries


def country_of(zone: str) -> str:
    """Its two letters; empty when the clock doesn't tell, as with UTC."""
    return _countries().get(zone, "")


def are_here(user: User, *, zone: str, language: str) -> None:
    """What a phone of theirs said just now. It says so each time the app is opened: written
    only when it's something else than before. An app that doesn't tell its zone yet is from
    before the privacy page spoke of this: nothing is kept then."""
    country = country_of(zone)
    if not country:
        return
    profile = Profile.of(user)
    if (profile.country, profile.language) != (country, language):
        Profile.objects.filter(pk=profile.pk).update(country=country, language=language)
