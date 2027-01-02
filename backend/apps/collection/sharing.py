"""
What other people see of an item, when its owner made it unlisted or public.

- Private items don't exist for anyone else (404). What's for followers or chosen people
  isn't here either: it's only in the app, for who is one of them (`apps.people.rules`).
- Purchase details appear only for the fields the owner chose to share
  (`Item.shared_acquisition_fields`); nothing by default.
- In a creation's materials, private materials are hidden and only counted, since they
  can be things the owner doesn't want to show (e.g. adult-themed stickers).
"""

from collections.abc import Iterable
from typing import Any

from django.conf import settings
from django.db.models import Q, QuerySet
from django.http import HttpRequest
from django.shortcuts import get_object_or_404
from django.urls import reverse
from django.utils.translation import gettext as _

from apps.collection.models import Item, ItemPhoto, Lot, Usage
from apps.core.media import shown_url
from apps.modules.registry import BY_SLUG


def is_shared(item: Item) -> bool:
    """Visible to whoever comes to it: not private or for some people only, archived, taken
    down, or an unfinished creation."""
    return item.visibility in Item.OPEN and is_finished(item)


def is_finished(item: Item, *, live: bool = False) -> bool:
    """And still there, whoever it's for. `live`: or being made right now."""
    return (
        item.archived_at is None
        and item.taken_down_at is None
        and (live or item.kind not in Item.MADE or item.published_at is not None)
    )


def in_drawer(item: Item) -> bool:
    """A material or tool with a page of its own in the app, for everyone."""
    return (
        item.kind not in Item.MADE and item.visibility == Item.Visibility.PUBLIC and is_shared(item)
    )


def share_url(item: Item, request: HttpRequest | None = None, *, live: bool = False) -> str | None:
    """Its link. Of something for followers or chosen people too: whoever isn't one of them
    finds a door there (`apps.people.services.door`). `live`: it's being made right now."""
    if item.visibility == Item.Visibility.PRIVATE or not is_finished(item, live=live):
        return None
    if settings.SITE_URL:
        return f"{settings.SITE_URL.rstrip('/')}/{BY_SLUG[item.module].path}/p/{item.pk}"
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
        Usage.objects.standing().filter(creation=creation).select_related("material", "part")
    )
    shown = [u for u in usages if is_shared(u.material)]
    return shown, len(usages) - len(shown)


def public_item(
    item: Item, request: HttpRequest, photos: Iterable[ItemPhoto] | None = None
) -> dict[str, Any]:
    """With all of its photos, unless only some are asked for."""
    materials, hidden = visible_materials(item) if item.kind == Item.Kind.CREATION else ([], 0)
    return {
        "id": item.id,
        "kind": item.kind,
        "name": item.name,
        "description": item.description,
        "unit": item.unit,
        "tags": sorted(tag.name for tag in item.tags.all()),
        "owner_name": item.owner.name or _("A collector"),
        "photos": [
            {
                "image": shown_url(photo.image, request),
                "thumbnail": shown_url(photo.thumbnail or photo.image, request),
                "caption": photo.caption,
            }
            for photo in (item.photos.all() if photos is None else photos)
        ],
        "purchases": [shared_lot(lot, item.shared_acquisition_fields) for lot in item.lots.all()]
        if item.shared_acquisition_fields
        else [],
        "materials": [
            {
                "name": usage.material.name,
                "kind": usage.material.kind,
                "part_name": usage.part.name if usage.part else None,
                "quantity": usage.quantity,
                "share_url": share_url(usage.material, request),
            }
            for usage in materials
        ],
        "hidden_materials": hidden,
        "sensitive": item.sensitive,
        "created_at": item.created_at,
    }


def standing() -> Q:
    """Finished and still there, whoever it's for."""
    return Q(
        Q(published_at__isnull=False) | ~Q(kind__in=Item.MADE),
        archived_at__isnull=True,
        taken_down_at__isnull=True,
        owner__is_active=True,
    )


def shared() -> Q:
    """What whoever comes to it may see (`is_shared`, for a query)."""
    return standing() & Q(visibility__in=Item.OPEN)


def shared_items() -> QuerySet[Item]:
    return Item.objects.filter(shared())


def behind_a_door(pk: Any) -> Item | None:
    """Something with a link that the web doesn't show: it's for followers or chosen people, or
    it's being made live right now. Only whose it is may be told."""
    live = Q(live_session__isnull=False, live_session__ended_at__isnull=True)
    return (
        Item.objects.filter(
            Q(visibility__in=Item.CLOSED, published_at__isnull=False) | live,
            pk=pk,
            kind__in=Item.MADE,
            archived_at__isnull=True,
            taken_down_at__isnull=True,
            owner__is_active=True,
        )
        .exclude(visibility=Item.Visibility.PRIVATE)
        .select_related("owner", "live_session")
        .first()
    )


def shared_item_or_404(pk: Any) -> Item:
    items = (
        shared_items()
        .select_related("owner")
        .prefetch_related(  # type: ignore[misc]
            "photos", "lots", "tags"
        )
    )  # django-stubs doesn't know taggit's manager; taggit supports prefetching it.
    return get_object_or_404(items, pk=pk)
