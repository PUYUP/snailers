"""
What other people see of an item, when its owner made it unlisted or public.

- Private items don't exist for anyone else (404).
- Purchase details appear only for the fields the owner chose to share
  (`Item.shared_acquisition_fields`); nothing by default.
- In a creation's materials, private materials are hidden and only counted, since they
  can be things the owner doesn't want to show (e.g. adult-themed stickers).
"""

from typing import Any

from django.conf import settings
from django.http import HttpRequest
from django.urls import reverse

from apps.collection.models import Item, Lot, Usage


def is_shared(item: Item) -> bool:
    return item.visibility != Item.Visibility.PRIVATE and item.archived_at is None


def share_url(item: Item, request: HttpRequest | None = None) -> str | None:
    if not is_shared(item):
        return None
    path = reverse("public_item_page", args=[item.pk])
    if settings.PUBLIC_BASE_URL:
        return settings.PUBLIC_BASE_URL.rstrip("/") + path
    return request.build_absolute_uri(path) if request else path


def shared_lot(lot: Lot, fields: list[str]) -> dict[str, Any]:
    """A purchase reduced to what the owner shares (units are never sensitive)."""
    shared = set(fields)
    return {
        "units": lot.units,
        "acquired_on": lot.acquired_on if "date" in shared else None,
        "unit_price": lot.unit_price if "price" in shared else None,
        "currency": lot.currency if "price" in shared and lot.unit_price is not None else None,
        "place": (lot.place or None) if "place" in shared else None,
        "place_url": (lot.place_url or None) if "place" in shared else None,
        "reason": (lot.reason or None) if "reason" in shared else None,
    }


def visible_materials(creation: Item) -> tuple[list[Usage], int]:
    """(usages of shared materials, number of hidden private ones), undone ones left out."""
    usages = list(
        Usage.objects.filter(creation=creation, reversal__isnull=True).select_related(
            "material", "part"
        )
    )
    shown = [u for u in usages if is_shared(u.material)]
    return shown, len(usages) - len(shown)
