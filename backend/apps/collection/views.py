"""Web pages of the collection (the REST API lives in `api/`)."""

from typing import Any

from django.http import HttpRequest, HttpResponse
from django.shortcuts import render

from apps.collection.models import Item
from apps.collection.sharing import public_item, share_url, shared_item_or_404
from apps.feed.web import public_page_url
from apps.modules import web


def public_item_page(request: HttpRequest, pk: Any) -> HttpResponse:
    """The page behind a share link."""
    item = shared_item_or_404(pk)
    context = {
        "item": public_item(item, request),
        "owner_url": public_page_url(item.owner, item.module, request),
        **web.links(item.module, share_url(item, request) or ""),
    }
    response = render(request, "collection/public_item.html", context)
    response["Cache-Control"] = "private, max-age=300"  # photo URLs inside expire
    response["X-Robots-Tag"] = "noindex" if item.visibility == Item.Visibility.UNLISTED else "all"
    return response
