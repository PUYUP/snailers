"""Web pages of the collection (the REST API lives in `api/`)."""

import math
from typing import Any

from django.http import HttpRequest, HttpResponse
from django.shortcuts import render

from apps.collection.models import Item
from apps.collection.sharing import public_item, share_url, shared_item_or_404
from apps.feed.looks import used_amount, used_name
from apps.feed.web import public_page_url
from apps.journal.showing import pages_of
from apps.modules import web

SWATCHES_ACROSS, SWATCHES_MOST = 8, 120  # in the picture the app sends (`Swatches` there)


def _pages(item: Item, request: HttpRequest) -> list[dict[str, Any]]:
    """What each page of a digital journal was made with, as the app shows it."""
    if item.kind != Item.Kind.PAGE:
        return []
    pages = []
    for page in pages_of(item, request):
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
        spent = [f"{hours} h"] * bool(hours) + [f"{minutes} min"] * bool(minutes)
        pages.append({"used": used, "swatches": page["swatches"], "minutes": " ".join(spent)})
    return pages


def public_item_page(request: HttpRequest, pk: Any) -> HttpResponse:
    """The page behind a share link."""
    item = shared_item_or_404(pk)
    context = {
        "item": public_item(item, request),
        "pages": _pages(item, request),
        "owner_url": public_page_url(item.owner, item.module, request),
        **web.links(item.module, share_url(item, request) or ""),
    }
    response = render(request, "collection/public_item.html", context)
    response["Cache-Control"] = "private, max-age=300"  # photo URLs inside expire
    response["X-Robots-Tag"] = "noindex" if item.visibility == Item.Visibility.UNLISTED else "all"
    return response
