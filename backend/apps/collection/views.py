"""Web pages of the collection (the REST API lives in `api/`)."""

import math
from typing import Any

from django.core.paginator import Page, Paginator
from django.http import HttpRequest, HttpResponse
from django.shortcuts import render
from django.utils import translation
from django.utils.formats import number_format
from django.utils.translation import gettext as _

from apps.collection.models import Item, ItemPhoto
from apps.collection.sharing import behind_a_door, public_item, share_url, shared_item_or_404
from apps.feed.looks import in_language, used_amount, used_name
from apps.feed.web import public_page_url
from apps.journal.showing import pages_of
from apps.modules import web

SWATCHES_ACROSS, SWATCHES_MOST = 8, 120  # in the picture the app sends (`Swatches` there)
PHOTOS = 24  # at a time
FEW = 12  # rows of a list; the others open with a tap


def _pages(item: Item, request: HttpRequest, photos: Page[ItemPhoto]) -> list[dict[str, Any]]:
    """What the pages of a digital journal in these photos were made with, as the app shows it."""
    if item.kind != Item.Kind.PAGE or not len(photos):
        return []
    pages = []
    first = photos.start_index()
    shown = pages_of(item, request)[first - 1 : photos.end_index()]
    for number, page in enumerate(shown, start=first):
        rows = math.ceil(min(len(page["used"]), SWATCHES_MOST) / SWATCHES_ACROSS)
        used = []
        for index, one in enumerate(page["used"]):
            down, across = divmod(index, SWATCHES_ACROSS)
            left, top = across / (SWATCHES_ACROSS - 1) * 100, down / max(1, rows - 1) * 100
            here = page["swatches"] and index < SWATCHES_MOST
            used.append(
                {
                    "name": used_name(one["kind"], one["id"]),
                    "amount": used_amount(one["kind"], one["amount"]),
                    "at": f"{left:.3f}% {top:.3f}% / {SWATCHES_ACROSS * 100}% auto" if here else "",
                }
            )
        hours, minutes = divmod(page["minutes"], 60)
        spent = [
            text
            for amount, text in (
                (hours, _("%(hours)s h") % {"hours": hours}),
                (minutes, _("%(minutes)s min") % {"minutes": minutes}),
            )
            if amount
        ]
        pages.append(
            {
                "number": number,
                "used": _folded(used, FEW * 2),
                "swatches": page["swatches"],
                "minutes": " ".join(spent),
            }
        )
    return pages


def _folded(rows: list[Any], few: int = FEW) -> dict[str, Any]:
    """The first few of a list, and the others apart from them."""
    return {"first": rows[:few], "others": rows[few:]}


def _bought(lot: dict[str, Any], unit: str) -> dict[str, Any]:
    """A purchase in words. Only English puts an s behind more of them."""
    units, price = lot["units"], lot["unit_price"]
    english = (translation.get_language() or "en").startswith("en")
    several = english and units != 1 and not unit.endswith("s")
    written = ""
    if price is not None:
        cents = 0 if price == int(price) else 2
        written = f"{lot['currency']} {number_format(price, cents, force_grouping=True)}"
    return {
        **lot,
        "amount": f"{units} {in_language(unit)}{'s' * several}" if unit else units,
        "price": written,
        "day": web.day(lot["acquired_on"]) if lot["acquired_on"] else "",
    }


def _door(request: HttpRequest, item: Item) -> HttpResponse:
    session = getattr(item, "live_session", None)
    context = {
        "name": item.owner.name or _("A collector"),
        "live": session is not None and session.is_live,
        "chosen": item.visibility == Item.Visibility.SELECTED,
        "followers": item.visibility == Item.Visibility.FOLLOWERS,
        **web.links(item.module, share_url(item, request, live=True) or ""),
    }
    response = render(request, "collection/door.html", context)
    response["Cache-Control"] = "no-store"  # what's for whom can change any moment
    response["X-Robots-Tag"] = "noindex"
    return response


def public_item_page(request: HttpRequest, pk: Any) -> HttpResponse:
    """The page behind a share link."""
    if (shut := behind_a_door(pk)) is not None:
        return _door(request, shut)
    item = shared_item_or_404(pk)
    photos = Paginator(item.photos.all(), PHOTOS).get_page(request.GET.get("page"))
    shown = public_item(item, request, photos)
    bought = [_bought(lot, item.unit) for lot in shown["purchases"]]
    context = {
        "item": shown,
        "photos": photos,
        "materials": _folded(shown["materials"]),
        "purchases": _folded(bought),
        "pages": _pages(item, request, photos),
        "owner_url": public_page_url(item.owner, item.module, request),
        **web.links(item.module, share_url(item, request) or ""),
    }
    response = render(request, "collection/public_item.html", context)
    response["Cache-Control"] = "private, max-age=300"  # photo URLs inside expire
    response["X-Robots-Tag"] = "noindex" if item.visibility == Item.Visibility.UNLISTED else "all"
    return response
