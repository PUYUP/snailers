"""From a page on the web to the same thing in the app."""

import datetime as dt
from typing import Any
from urllib.parse import quote

from django.conf import settings
from django.utils import translation
from django.utils.formats import date_format

from apps.modules.registry import BY_SLUG


def links(module: str, address: str) -> dict[str, Any]:
    """For `web/page.html`: the site, and where "open the app" goes from the page at
    `address`. `url` gets the app; `intent` (Android) opens it right here if it's installed."""
    site = settings.SITE_URL.rstrip("/")
    package = BY_SLUG[module].android
    get = f"{site}/"
    if module in settings.ON_GOOGLE_PLAY and package:
        get = f"https://play.google.com/store/apps/details?id={package}"
    app: dict[str, str] = {"url": get, "intent": get}
    if package and address.startswith("https://"):
        app["intent"] = (
            f"intent://{address.removeprefix('https://')}#Intent;scheme=https;package={package};"
            f"S.browser_fallback_url={quote(get, safe='')};end"
        )
    return {"site": site, "app": app}


def day(at: dt.date) -> str:
    """ "5 Dec 2026", in other languages as they write it."""
    english = (translation.get_language() or "en").startswith("en")
    return date_format(at, "j M Y" if english else "DATE_FORMAT")
