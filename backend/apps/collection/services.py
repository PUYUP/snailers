"""
All writes to the collection. Each function writes the change, its stock movements and
its ledger events in one transaction, so the history can never disagree with the data.

Stock rules (online mode): a part's stock never goes below zero; usage and losses take
from the oldest lot first (FIFO); a reversal puts units back into the lots they came from.
"""

import datetime as dt
import uuid
from collections import defaultdict
from collections.abc import Iterable
from decimal import Decimal
from typing import Any

from django.db import transaction
from django.db.models import Sum
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from apps.collection.models import (
    Item,
    ItemEvent,
    ItemPart,
    ItemPhoto,
    Lot,
    StockMovement,
    Usage,
    UsageReversal,
)
from apps.users.models import User

ITEM_FIELDS = (
    "name",
    "description",
    "unit",
    "status",
    "visibility",
    "shared_acquisition_fields",
)
LOT_FIELDS = (
    "acquired_on",
    "unit_price",
    "currency",
    "place",
    "place_url",
    "reason",
    "notes",
)


# ---------------------------------------------------------------------------- items ----


@transaction.atomic
def create_item(
    owner: User,
    *,
    kind: str,
    name: str,
    parts: Iterable[dict[str, Any]] = (),
    tags: Iterable[str] = (),
    id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
    **fields: Any,
) -> Item:
    parts = list(parts)
    if kind != Item.Kind.CONSUMABLE and parts:
        raise ValidationError({"parts": ["Only consumable items can be broken down into parts."]})

    item = Item(owner=owner, kind=kind, name=name, **fields)
    if id is not None:
        item.id = id
    item.save()
    _set_tags(item, tags)

    if parts:
        ItemPart.objects.bulk_create(
            ItemPart(item=item, name=p["name"], per_unit=p.get("per_unit", 1), position=i)
            for i, p in enumerate(parts)
        )
    else:
        default = ItemPart.objects.create(item=item, is_default=True)
        if kind == Item.Kind.CREATION:  # a creation exists exactly once
            _move(default, 1, StockMovement.Reason.CREATED, occurred_at=occurred_at)

    _event(
        item,
        owner,
        ItemEvent.Type.CREATED,
        {
            "kind": kind,
            "name": name,
            "parts": [{"name": p["name"], "per_unit": p.get("per_unit", 1)} for p in parts],
            "tags": sorted(t.name for t in item.tags.all()),
        },
        occurred_at,
    )
    return item


@transaction.atomic
def update_item(
    item: Item,
    actor: User,
    *,
    occurred_at: dt.datetime | None = None,
    **changes: Any,
) -> Item:
    item = Item.objects.select_for_update().get(pk=item.pk)
    diff: dict[str, dict[str, Any]] = {}

    for field in ITEM_FIELDS:
        if field in changes and changes[field] != getattr(item, field):
            diff[field] = {"old": getattr(item, field), "new": changes[field]}
            setattr(item, field, changes[field])

    if "archived" in changes and changes["archived"] != (item.archived_at is not None):
        diff["archived"] = {"old": not changes["archived"], "new": changes["archived"]}
        item.archived_at = timezone.now() if changes["archived"] else None

    if "tags" in changes:
        old = sorted(t.name for t in item.tags.all())
        _set_tags(item, changes["tags"])
        new = sorted(t.name for t in item.tags.all())
        if old != new:
            diff["tags"] = {"old": old, "new": new}

    if diff:
        item.save()
        _event(item, actor, ItemEvent.Type.UPDATED, {"changes": diff}, occurred_at)
    return item


def normalize_tag(name: str) -> str:
    """Hashtags are stored lowercase and without the leading '#'."""
    return name.strip().lstrip("#").strip().lower()


def _set_tags(item: Item, names: Iterable[str]) -> None:
    item.tags.set(sorted({n for n in map(normalize_tag, names) if n}))


# ----------------------------------------------------------------------------- lots ----


@transaction.atomic
def add_lot(
    item: Item,
    actor: User,
    *,
    units: int = 1,
    id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
    **fields: Any,
) -> Lot:
    if item.kind == Item.Kind.CREATION:
        raise ValidationError("Creations are made, not bought.")
    lot = Lot(item=item, units=units, **fields)
    if id is not None:
        lot.id = id
    lot.save()

    added = []
    if item.tracks_stock:
        for part in ItemPart.objects.select_for_update().filter(item=item):
            _move(
                part,
                units * part.per_unit,
                StockMovement.Reason.ACQUIRED,
                lot=lot,
                occurred_at=occurred_at,
            )
            added.append({"part": part.name, "quantity": units * part.per_unit})

    _event(
        item,
        actor,
        ItemEvent.Type.ACQUIRED,
        {"lot": str(lot.id), "units": units, "added": added, **_lot_snapshot(lot)},
        occurred_at,
    )
    return lot


@transaction.atomic
def update_lot(
    lot: Lot,
    actor: User,
    *,
    occurred_at: dt.datetime | None = None,
    **changes: Any,
) -> Lot:
    lot = Lot.objects.select_for_update().get(pk=lot.pk)
    diff = {}
    for field in LOT_FIELDS:
        if field in changes and changes[field] != getattr(lot, field):
            diff[field] = {"old": _json(getattr(lot, field)), "new": _json(changes[field])}
            setattr(lot, field, changes[field])
    if diff:
        lot.save()
        _event(
            lot.item,
            actor,
            ItemEvent.Type.LOT_UPDATED,
            {"lot": str(lot.id), "changes": diff},
            occurred_at,
        )
    return lot


def _lot_snapshot(lot: Lot) -> dict[str, Any]:
    return {field: _json(getattr(lot, field)) for field in LOT_FIELDS if getattr(lot, field)}


# ---------------------------------------------------------------------------- usage ----


@transaction.atomic
def use_material(
    actor: User,
    *,
    creation: Item,
    material: Item,
    part: ItemPart | None = None,
    quantity: int | None = None,
    note: str = "",
    id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
) -> Usage:
    if creation.kind != Item.Kind.CREATION:
        raise ValidationError({"creation": ["Materials can only be used in a creation."]})
    if material.pk == creation.pk:
        raise ValidationError({"material": ["A creation can't be made from itself."]})
    if material.status != Item.Status.ACTIVE:
        raise ValidationError({"material": [f"This item is {material.get_status_display()}."]})
    if _is_made_from(material, creation):
        raise ValidationError({"material": [f"{material} is itself made from {creation}."]})

    if not material.tracks_stock:
        if quantity is not None or part is not None:
            raise ValidationError({"quantity": ["Durable items are used without a quantity."]})
    else:
        part = _resolve_part(material, part)
        if not quantity or quantity < 1:
            raise ValidationError({"quantity": ["Enter how many were used."]})

    usage = Usage(
        creation=creation,
        material=material,
        part=part,
        quantity=quantity,
        note=note,
        actor=actor,
        occurred_at=occurred_at or timezone.now(),
    )
    if id is not None:
        usage.id = id
    usage.save()

    if part is not None and quantity:
        part = ItemPart.objects.select_for_update().get(pk=part.pk)
        for lot_id, taken in _take_fifo(part, quantity):
            _move(
                part,
                -taken,
                StockMovement.Reason.USED,
                lot_id=lot_id,
                usage=usage,
                occurred_at=usage.occurred_at,
            )

    detail = {"usage": str(usage.id), "part": part.name if part else None, "quantity": quantity}
    _event(
        material,
        actor,
        ItemEvent.Type.USED,
        {**detail, "creation": _ref(creation)},
        usage.occurred_at,
    )
    _event(
        creation,
        actor,
        ItemEvent.Type.MATERIAL_ADDED,
        {**detail, "material": _ref(material)},
        usage.occurred_at,
    )
    return usage


@transaction.atomic
def reverse_usage(
    usage: Usage,
    actor: User,
    *,
    note: str = "",
    occurred_at: dt.datetime | None = None,
) -> UsageReversal:
    usage = Usage.objects.select_for_update().get(pk=usage.pk)
    if UsageReversal.objects.filter(usage=usage).exists():
        raise ValidationError("This usage was already undone.")
    reversal = UsageReversal.objects.create(
        usage=usage, note=note, actor=actor, occurred_at=occurred_at or timezone.now()
    )

    if usage.part_id is not None:
        part = ItemPart.objects.select_for_update().get(pk=usage.part_id)
        for movement in usage.movements.filter(reason=StockMovement.Reason.USED):
            _move(
                part,
                -movement.delta,
                StockMovement.Reason.USAGE_REVERSED,
                lot_id=movement.lot_id,
                usage=usage,
                occurred_at=reversal.occurred_at,
            )

    detail = {
        "usage": str(usage.id),
        "part": usage.part.name if usage.part else None,
        "quantity": usage.quantity,
        "note": note,
    }
    _event(
        usage.material,
        actor,
        ItemEvent.Type.USAGE_REVERSED,
        {**detail, "creation": _ref(usage.creation)},
        reversal.occurred_at,
    )
    _event(
        usage.creation,
        actor,
        ItemEvent.Type.USAGE_REVERSED,
        {**detail, "material": _ref(usage.material)},
        reversal.occurred_at,
    )
    return reversal


def _resolve_part(material: Item, part: ItemPart | None) -> ItemPart:
    parts = list(material.parts.all())
    if part is None:
        if len(parts) != 1:
            raise ValidationError({"part": ["Choose which part of this item was used."]})
        return parts[0]
    if part.item_id != material.pk:
        raise ValidationError({"part": ["This part belongs to another item."]})
    return part


def _is_made_from(item: Item, ancestor: Item) -> bool:
    """Whether `ancestor` is (transitively) one of `item`'s materials."""
    frontier, seen = {item.pk}, set()
    while frontier:
        seen |= frontier
        frontier = (
            set(
                Usage.objects.filter(creation_id__in=frontier, reversal__isnull=True).values_list(
                    "material_id", flat=True
                )
            )
            - seen
        )
        if ancestor.pk in frontier:
            return True
    return False


# ---------------------------------------------------------------------------- stock ----


@transaction.atomic
def adjust_stock(
    part: ItemPart,
    actor: User,
    *,
    delta: int,
    reason: str = StockMovement.Reason.ADJUSTED,
    note: str = "",
    occurred_at: dt.datetime | None = None,
) -> list[StockMovement]:
    """Manual correction (+/-) or loss (-). Removals take from the oldest lot first."""
    if not part.item.tracks_stock:
        raise ValidationError("Durable items have no stock; set their status instead.")
    if reason not in (StockMovement.Reason.ADJUSTED, StockMovement.Reason.LOST):
        raise ValidationError({"reason": ["Use 'adjusted' or 'lost'."]})
    if delta == 0 or (reason == StockMovement.Reason.LOST and delta > 0):
        raise ValidationError({"delta": ["Enter how many to add (+) or remove (-)."]})

    part = ItemPart.objects.select_for_update().get(pk=part.pk)
    allocation: list[tuple[uuid.UUID | None, int]]
    if delta > 0:
        allocation = [(None, delta)]
    else:
        allocation = [(lot_id, -n) for lot_id, n in _take_fifo(part, -delta)]
    movements = [
        _move(part, n, reason, lot_id=lot_id, note=note, occurred_at=occurred_at)
        for lot_id, n in allocation
    ]
    _event(
        part.item,
        actor,
        ItemEvent.Type.STOCK_ADJUSTED,
        {"part": part.name, "delta": delta, "reason": reason, "note": note},
        occurred_at,
    )
    return movements


def _take_fifo(part: ItemPart, quantity: int) -> list[tuple[uuid.UUID | None, int]]:
    """Which lots `quantity` units come from: oldest first, then lot-less stock.
    The caller must hold a lock on `part`."""
    if part.quantity < quantity:
        raise ValidationError(
            {"quantity": [f"Only {part.quantity} left of {part}; can't use {quantity}."]}
        )
    remaining: dict[uuid.UUID | None, int] = defaultdict(int)
    for row in part.movements.values("lot_id").annotate(total=Sum("delta")):
        remaining[row["lot_id"]] = row["total"]
    lot_order = list(
        Lot.objects.filter(pk__in=[k for k in remaining if k]).values_list("pk", flat=True)
    )

    allocation, needed = [], quantity
    for lot_id in [*lot_order, None]:
        if needed == 0:
            break
        taken = min(needed, max(remaining.get(lot_id, 0), 0))
        if taken:
            allocation.append((lot_id, taken))
            needed -= taken
    return allocation


def _move(
    part: ItemPart,
    delta: int,
    reason: str,
    *,
    lot: Lot | None = None,
    lot_id: uuid.UUID | None = None,
    usage: Usage | None = None,
    note: str = "",
    occurred_at: dt.datetime | None = None,
) -> StockMovement:
    movement = StockMovement.objects.create(
        part=part,
        lot_id=lot.pk if lot else lot_id,
        delta=delta,
        reason=reason,
        usage=usage,
        note=note,
        occurred_at=occurred_at or timezone.now(),
    )
    part.quantity += delta
    part.save(update_fields=["quantity", "updated_at"])
    return movement


# --------------------------------------------------------------------------- photos ----


@transaction.atomic
def add_photo(item: Item, actor: User, *, image: Any, caption: str = "") -> ItemPhoto:
    position = item.photos.count()
    photo = ItemPhoto.objects.create(item=item, image=image, caption=caption, position=position)
    _event(
        item,
        actor,
        ItemEvent.Type.PHOTO_ADDED,
        {"photo": str(photo.id), "caption": caption},
    )
    return photo


@transaction.atomic
def update_photo(photo: ItemPhoto, actor: User, **changes: Any) -> ItemPhoto:
    diff = {}
    for field in ("caption", "position"):
        if field in changes and changes[field] != getattr(photo, field):
            diff[field] = {"old": getattr(photo, field), "new": changes[field]}
            setattr(photo, field, changes[field])
    if diff:
        photo.save()
        _event(
            photo.item,
            actor,
            ItemEvent.Type.PHOTO_UPDATED,
            {"photo": str(photo.id), "changes": diff},
        )
    return photo


@transaction.atomic
def remove_photo(photo: ItemPhoto, actor: User) -> None:
    _event(
        photo.item,
        actor,
        ItemEvent.Type.PHOTO_REMOVED,
        {"photo": str(photo.id), "caption": photo.caption, "file": photo.image.name},
    )
    photo.delete()  # the file stays in storage; the event keeps its name


# --------------------------------------------------------------------------- ledger ----


def _event(
    item: Item,
    actor: User,
    type: str,
    payload: dict[str, Any],
    occurred_at: dt.datetime | None = None,
) -> ItemEvent:
    return ItemEvent.objects.create(
        item=item,
        actor=actor,
        type=type,
        payload=payload,
        occurred_at=occurred_at or timezone.now(),
    )


def _ref(item: Item) -> dict[str, str]:
    return {"id": str(item.id), "name": item.name}


def _json(value: Any) -> Any:
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, dt.date):
        return value.isoformat()
    return value
