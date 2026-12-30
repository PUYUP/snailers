"""
All writes to the collection. Each function writes the change, its stock movements and
its ledger events in one transaction, so the history can never disagree with the data.

Stock rules: a part's stock never goes below zero; usage and losses take from the oldest lot
first (FIFO); a reversal puts units back into the lots they came from.

`late` is for what was done without a connection and is told only now. It happened, whatever
the count says by now: what was used was there, so stock that's missing is made up for by a
correction in the history instead of a refusal; no more is lost than there is; and what was
changed elsewhere in the meantime isn't put back to what it was before that.

Consumables keep their status in step with their stock: when the last unit goes they are
marked used up, and stock coming back (a purchase, a reversal, a correction) makes them
active again. Broken, lost and wanted are never changed that way.

Lock order, to stay clear of deadlocks: the item first, then its parts.
"""

import datetime as dt
import uuid
from collections import defaultdict
from collections.abc import Iterable, Sequence
from decimal import Decimal
from typing import Any

from django.contrib.contenttypes.models import ContentType
from django.db import connection, transaction
from django.db.models import F, Sum
from django.db.models.functions import Coalesce, TruncDate
from django.utils import timezone
from django.utils.translation import gettext as _
from django.utils.translation import gettext_noop
from rest_framework.exceptions import ValidationError
from rest_framework.fields import IntegerField

from apps.activity import services as activity
from apps.activity.models import Activity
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
from apps.core.media import forget_files
from apps.core.models import UUIDTaggedItem
from apps.core.tags import normalize_tag
from apps.core.uploads import StoredPhoto, claimed
from apps.modules import registry as modules
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.users.models import User

ITEM_FIELDS = (
    "name",
    "description",
    "unit",
    "status",
    "visibility",
    "shared_acquisition_fields",
    "sensitive",
    "minutes_spent",
    "pack",
    "buy_again",
)
ONLY_CREATIONS_TAKE_TIME = gettext_noop("Only creations take time to make.")
ONLY_CREATIONS_DRESS_UP = gettext_noop("Only creations have a washi pack.")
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
    module: str = modules.DEFAULT,
    parts: Iterable[dict[str, Any]] = (),
    tags: Iterable[str] = (),
    materials: Iterable[dict[str, Any]] = (),
    purchase: dict[str, Any] | None = None,
    draft: bool = False,
    id: uuid.UUID | None = None,
    part_id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
    late: bool = False,
    **fields: Any,
) -> Item:
    """`materials` (creations only): [{material, part?, quantity?, note?, id?}], used in
    the same transaction: if one can't be used (e.g. not enough left), nothing is saved.
    `purchase` (not for creations): what `add_lot` takes, in the same transaction too.
    `part_id`: of its one part, when it isn't broken down into `parts`."""
    if kind == Item.Kind.PAGE:
        raise ValidationError({"kind": ["A page is made in the digital journal."]})
    parts, materials = list(parts), list(materials)
    info = modules.get(module)
    if info is None or not info.is_available:
        raise ValidationError(
            {"module": [_("%(name)s isn't open yet.") % {"name": info.name if info else module}]}
        )
    if (
        kind == Item.Kind.CREATION
        and fields.get("status", Item.Status.ACTIVE) != Item.Status.ACTIVE
    ):
        raise ValidationError({"status": [_("A creation can't be on a wishlist.")]})
    if kind != Item.Kind.CONSUMABLE and parts:
        raise ValidationError(
            {"parts": [_("Only consumable items can be broken down into parts.")]}
        )
    if kind != Item.Kind.CREATION and fields.get("minutes_spent"):
        raise ValidationError({"minutes_spent": [_(ONLY_CREATIONS_TAKE_TIME)]})
    if kind != Item.Kind.CREATION and fields.get("pack"):
        raise ValidationError({"pack": [_(ONLY_CREATIONS_DRESS_UP)]})
    if kind != Item.Kind.CREATION and materials:
        raise ValidationError({"materials": [_("Only creations are made from materials.")]})

    item = Item(owner=owner, module=module, kind=kind, name=name, **fields)
    if kind == Item.Kind.CREATION and not draft:  # a draft is published later
        item.published_at = occurred_at or timezone.now()
    if id is not None:
        item.id = id
    item.save()
    set_tags(item, tags)

    if parts:
        ItemPart.objects.bulk_create(
            ItemPart(
                id=p.get("id") or uuid.uuid7(),
                item=item,
                name=p["name"],
                per_unit=p.get("per_unit", 1),
                position=i,
            )
            for i, p in enumerate(parts)
        )
    else:
        default = ItemPart.objects.create(id=part_id or uuid.uuid7(), item=item, is_default=True)
        if kind == Item.Kind.CREATION:  # a creation exists exactly once
            _move(default, 1, StockMovement.Reason.CREATED, occurred_at=occurred_at)

    _event(
        item,
        owner,
        ItemEvent.Type.CREATED,
        {
            "module": module,
            "kind": kind,
            "name": name,
            "parts": [{"name": p["name"], "per_unit": p.get("per_unit", 1)} for p in parts],
            "tags": sorted(t.name for t in item.tags.all()),
        },
        occurred_at,
    )
    if item.published_at is not None:
        activity.record(owner, Activity.Type.PUBLISHED, item, occurred_at=item.published_at)
    _shown([item], owner)
    for entry in materials:
        material: Item = entry["material"]
        try:
            use_material(
                owner,
                creation=item,
                material=material,
                part=entry.get("part"),
                quantity=entry.get("quantity"),
                note=entry.get("note", ""),
                id=entry.get("id"),
                occurred_at=occurred_at,
                late=late,
            )
        except ValidationError as error:
            raise ValidationError(
                {"materials": [f"{material}: {_first_message(error)}"]}
            ) from error
    if purchase is not None:
        add_lot(item, owner, **{"occurred_at": occurred_at, **purchase})
        item.refresh_from_db()
    return item


def _first_message(error: ValidationError) -> str:
    detail: Any = error.detail
    while isinstance(detail, (dict, list)) and detail:
        detail = next(iter(detail.values())) if isinstance(detail, dict) else detail[0]
    return str(detail)


@transaction.atomic
def update_item(
    item: Item,
    actor: User,
    *,
    occurred_at: dt.datetime | None = None,
    late: bool = False,
    announce: bool = True,
    **changes: Any,
) -> Item:
    """`announce=False` when the caller tells the feed what's new to see itself."""
    item = Item.objects.select_for_update().get(pk=item.pk)
    if late and occurred_at:
        changes = _not_changed_since(item, ItemEvent.Type.UPDATED, changes, occurred_at)
    if changes.get("status") == Item.Status.WANTED and item.status != Item.Status.WANTED:
        if item.kind == Item.Kind.CREATION:
            raise ValidationError({"status": [_("A creation can't be on a wishlist.")]})
        if item.lots.exists():
            raise ValidationError({"status": [_("You already bought this, so it's not wanted.")]})
    if changes.get("minutes_spent") and item.kind != Item.Kind.CREATION:
        raise ValidationError({"minutes_spent": [_(ONLY_CREATIONS_TAKE_TIME)]})
    if changes.get("pack") and item.kind != Item.Kind.CREATION:
        raise ValidationError({"pack": [_(ONLY_CREATIONS_DRESS_UP)]})
    if changes.get("buy_again") and item.kind == Item.Kind.CREATION:
        raise ValidationError({"buy_again": [_("A creation can't be on a wishlist.")]})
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
        set_tags(item, changes["tags"])
        new = sorted(t.name for t in item.tags.all())
        if old != new:
            diff["tags"] = {"old": old, "new": new}

    if diff:
        item.save()
        _event(item, actor, ItemEvent.Type.UPDATED, {"changes": diff}, occurred_at)
        if announce:
            _shown([item], actor)
    return item


# --------------------------------------------------------------------------- drawer ----


def _shown(items: Iterable[Item], actor: User) -> None:
    """Those of them that others see from now on in their owner's drawer, for the first
    time: the feed says so, once for all of them."""
    now = timezone.now()
    new = [
        item
        for item in items
        if item.kind not in Item.MADE
        and item.visibility == Item.Visibility.PUBLIC
        and item.status != Item.Status.WANTED
        and item.archived_at is None
        and item.shown_at is None
    ]
    for item in new:
        item.shown_at = item.updated_at = now
    if new:
        rows = Item.objects.filter(pk__in=[item.pk for item in new])
        rows.update(shown_at=now, updated_at=now)
    if still_have := [item for item in new if item.status == Item.Status.ACTIVE]:
        activity.record_shown(actor, still_have)


@transaction.atomic
def arrange_drawer(
    owner: User,
    *,
    add: Iterable[uuid.UUID] = (),
    remove: Iterable[uuid.UUID] = (),
    favorites: Sequence[uuid.UUID] | None = None,
) -> None:
    """What others see of the owner's materials and tools, many at a time, and which of it
    comes first (`favorites`, in that order; None leaves them as they are)."""
    public, private = set(add), set(remove)
    wanted = public | private | set(favorites or ())
    mine = Item.objects.select_for_update().filter(owner=owner, pk__in=wanted)
    found = list(mine.exclude(kind__in=Item.MADE).order_by("pk"))
    if len(found) != len(wanted):
        raise ValidationError(_("One of these isn't a material or tool of yours."))
    now = timezone.now()
    changed, events = [], []
    for item in found:
        visibility = Item.Visibility.PUBLIC if item.pk in public else item.visibility
        if item.pk in private:
            visibility = Item.Visibility.PRIVATE
        if visibility != item.visibility:
            diff = {"visibility": {"old": item.visibility, "new": visibility}}
            events.append(
                ItemEvent(
                    item=item,
                    actor=owner,
                    type=ItemEvent.Type.UPDATED,
                    payload={"changes": diff},
                    occurred_at=now,
                )
            )
            item.visibility, item.updated_at = visibility, now
            changed.append(item)
    Item.objects.bulk_update(changed, ["visibility", "updated_at"], batch_size=500)
    ItemEvent.objects.bulk_create(events, batch_size=500)
    _shown([item for item in found if item.pk in public | private], owner)
    if favorites is not None:
        Item.objects.filter(owner=owner, favorite__isnull=False).update(favorite=None)
        for place, pk in enumerate(favorites):
            Item.objects.filter(pk=pk).update(favorite=place)


@transaction.atomic
def wish_for(user: User, seen: Item) -> Item:
    """Something from someone's drawer, on the user's own wishlist. Once, however often."""
    if seen.owner_id == user.pk:
        raise ValidationError(_("This is yours already."))
    User.objects.select_for_update().get(pk=user.pk)  # one at a time, so never twice
    if wish := Item.objects.filter(owner=user, wished_from=seen).order_by("created_at").last():
        if wish.archived_at is not None:
            wish = update_item(wish, user, archived=False)
        return wish
    profile = getattr(seen.owner, "profile", None)
    maker = f"@{profile.handle}" if profile and profile.handle else seen.owner.name
    maker = maker or _("A collector")
    return create_item(
        user,
        kind=seen.kind,
        name=seen.name,
        module=seen.module,
        status=Item.Status.WANTED,
        description=_("Seen in %(maker)s's drawer.") % {"maker": maker},
        tags=[tag.name for tag in seen.tags.all()],
        wished_from=seen,
    )


def unwish(user: User, seen: Item) -> None:
    """Off the wishlist again, unless it was bought since."""
    for wish in Item.objects.filter(
        owner=user, wished_from=seen, status=Item.Status.WANTED, archived_at__isnull=True
    ):
        update_item(wish, user, archived=True)


def _not_changed_since(
    item: Item, type: str, changes: dict[str, Any], at: dt.datetime, **about: str
) -> dict[str, Any]:
    """`changes` without what somebody changed again after `at`: the later one stays, also
    when this one arrives after it. `about`: what else the payload of those has to say."""
    later = ItemEvent.objects.filter(item=item, type=type, occurred_at__gt=at)
    fields: set[str] = set()
    for payload in later.values_list("payload", flat=True):
        if not payload.get("automatic") and about.items() <= payload.items():
            fields |= payload["changes"].keys()
    return {field: value for field, value in changes.items() if field not in fields}


def set_tags(item: Item, names: Iterable[str]) -> None:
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
        raise ValidationError(_("Creations are made, not bought."))
    item = Item.objects.select_for_update().get(pk=item.pk)
    if item.status == Item.Status.WANTED:  # bought from the wishlist: now it's owned
        item = update_item(item, actor, status=Item.Status.ACTIVE, occurred_at=occurred_at)
    if item.buy_again:
        item = update_item(item, actor, buy_again=False, occurred_at=occurred_at)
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
    _sync_status(item, actor, stock_added=True, occurred_at=occurred_at)
    return lot


@transaction.atomic
def update_lot(
    lot: Lot,
    actor: User,
    *,
    occurred_at: dt.datetime | None = None,
    late: bool = False,
    **changes: Any,
) -> Lot:
    lot = Lot.objects.select_for_update().get(pk=lot.pk)
    if late and occurred_at:
        about = {"lot": str(lot.id)}
        changes = _not_changed_since(
            lot.item, ItemEvent.Type.LOT_UPDATED, changes, occurred_at, **about
        )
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
    late: bool = False,
) -> Usage:
    if creation.kind != Item.Kind.CREATION:
        raise ValidationError({"creation": [_("Materials can only be used in a creation.")]})
    if material.pk == creation.pk:
        raise ValidationError({"material": [_("A creation can't be made from itself.")]})
    if material.module != creation.module:
        raise ValidationError(
            {
                "material": [
                    _("%(material)s belongs to another hobby than %(creation)s.")
                    % {"material": material, "creation": creation}
                ]
            }
        )
    material = Item.objects.select_for_update().get(pk=material.pk)
    if material.status != Item.Status.ACTIVE and not late:
        raise ValidationError(
            {
                "material": [
                    _("This item is %(status)s.") % {"status": _(material.get_status_display())}
                ]
            }
        )
    if _is_made_from(material, creation):
        raise ValidationError(
            {
                "material": [
                    _("%(material)s is itself made from %(creation)s.")
                    % {"material": material, "creation": creation}
                ]
            }
        )

    if not material.tracks_stock:
        if quantity is not None or part is not None:
            raise ValidationError({"quantity": [_("Durable items are used without a quantity.")]})
    else:
        part = _resolve_part(material, part)
        if not quantity or quantity < 1:
            raise ValidationError({"quantity": [_("Enter how many were used.")]})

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
        # A creation is there once, and in one place.
        if late and part.quantity < quantity and material.kind != Item.Kind.CREATION:
            _make_up_for(part, quantity - part.quantity, material, actor, usage.occurred_at)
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
    _sync_status(material, actor, occurred_at=usage.occurred_at)
    return usage


@transaction.atomic
def reverse_usage(
    usage: Usage,
    actor: User,
    *,
    note: str = "",
    occurred_at: dt.datetime | None = None,
    late: bool = False,
) -> UsageReversal:
    usage = Usage.objects.select_for_update().get(pk=usage.pk)
    if undone := UsageReversal.objects.filter(usage=usage).first():
        if late:
            return undone
        raise ValidationError(_("This usage was already undone."))
    reversal = UsageReversal.objects.create(
        usage=usage, note=note, actor=actor, occurred_at=occurred_at or timezone.now()
    )

    material = Item.objects.select_for_update().get(pk=usage.material_id)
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
    _sync_status(material, actor, stock_added=True, occurred_at=reversal.occurred_at)
    return reversal


def _resolve_part(material: Item, part: ItemPart | None) -> ItemPart:
    parts = list(material.parts.all())
    if part is None:
        if len(parts) != 1:
            raise ValidationError({"part": [_("Choose which part of this item was used.")]})
        return parts[0]
    if part.item_id != material.pk:
        raise ValidationError({"part": [_("This part belongs to another item.")]})
    return part


def _is_made_from(item: Item, ancestor: Item) -> bool:
    """Whether `ancestor` is (transitively) one of `item`'s materials."""
    frontier, seen = {item.pk}, set()
    while frontier:
        seen |= frontier
        frontier = (
            set(
                Usage.objects.standing()
                .filter(creation_id__in=frontier)
                .values_list("material_id", flat=True)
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
    id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
    late: bool = False,
) -> list[StockMovement]:
    """Manual correction (+/-) or loss (-). Removals take from the oldest lot first. `id`: of
    its place in the history, so it's never written down twice."""
    if part.item.kind == Item.Kind.DURABLE:
        raise ValidationError(_("Durable items have no stock; set their status instead."))
    if part.item.kind == Item.Kind.CREATION:
        raise ValidationError(_("A creation always exists exactly once; its stock can't change."))
    if reason not in (StockMovement.Reason.ADJUSTED, StockMovement.Reason.LOST):
        raise ValidationError({"reason": [_("Use 'adjusted' or 'lost'.")]})
    if delta == 0 or (reason == StockMovement.Reason.LOST and delta > 0):
        raise ValidationError({"delta": [_("Enter how many to add (+) or remove (-).")]})

    item = Item.objects.select_for_update().get(pk=part.item_id)
    part = ItemPart.objects.select_for_update().get(pk=part.pk)
    if late:
        delta = max(delta, -part.quantity)
        if delta == 0:
            return []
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
        id=id,
    )
    _sync_status(item, actor, stock_added=delta > 0, occurred_at=occurred_at)
    return movements


def _make_up_for(
    part: ItemPart, missing: int, item: Item, actor: User, occurred_at: dt.datetime
) -> None:
    """There was more of it than written down, or it couldn't have been used. The caller must
    hold a lock on `part`, and takes the units right away."""
    _move(part, missing, StockMovement.Reason.ADJUSTED, occurred_at=occurred_at)
    _event(
        item,
        actor,
        ItemEvent.Type.STOCK_ADJUSTED,
        {
            "part": part.name,
            "delta": missing,
            "reason": StockMovement.Reason.ADJUSTED,
            "note": "",
            "automatic": True,
        },
        occurred_at,
    )


def _take_fifo(part: ItemPart, quantity: int) -> list[tuple[uuid.UUID | None, int]]:
    """Which lots `quantity` units come from: oldest first, then lot-less stock.
    The caller must hold a lock on `part`."""
    if part.quantity < quantity:
        raise ValidationError(
            {
                "quantity": [
                    _("Only %(left)s left of %(part)s; can't use %(quantity)s.")
                    % {"left": part.quantity, "part": part, "quantity": quantity}
                ]
            }
        )
    remaining: dict[uuid.UUID | None, int] = defaultdict(int)
    for row in part.movements.values("lot_id").annotate(total=Sum("delta")):
        remaining[row["lot_id"]] = row["total"]
    # Oldest purchase first; one without a date counts from when it was recorded.
    lot_order = list(
        Lot.objects.filter(pk__in=[k for k in remaining if k])
        .order_by(Coalesce("acquired_on", TruncDate("created_at")), "created_at")
        .values_list("pk", flat=True)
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
    if part.quantity + delta > ItemPart.MOST:
        too_many = IntegerField.default_error_messages["max_value"]
        raise ValidationError(too_many.format(max_value=ItemPart.MOST))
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


def _sync_status(
    item: Item,
    actor: User,
    *,
    stock_added: bool = False,
    occurred_at: dt.datetime | None = None,
) -> None:
    """A consumable whose last unit just went is used up; one that got stock back is
    active again. `stock_added` says whether this change added stock: taking units from
    an item the owner marked used up by hand doesn't bring it back. The caller must hold
    a lock on `item`."""
    if item.kind != Item.Kind.CONSUMABLE:
        return
    in_stock = item.parts.filter(quantity__gt=0).exists()
    if item.status == Item.Status.ACTIVE and not in_stock:
        new = Item.Status.USED_UP
    elif item.status == Item.Status.USED_UP and in_stock and stock_added:
        new = Item.Status.ACTIVE
    else:
        return
    diff = {"status": {"old": item.status, "new": new}}
    item.status = new
    item.save(update_fields=["status", "updated_at"])
    _event(item, actor, ItemEvent.Type.UPDATED, {"changes": diff, "automatic": True}, occurred_at)


# --------------------------------------------------------------------------- photos ----


def add_photo(
    item: Item,
    actor: User,
    *,
    photo: str,
    caption: str = "",
    id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
) -> ItemPhoto:
    """`photo`: the token of one the app uploaded (`apps.core.uploads`)."""
    with claimed(actor, photo, "collection") as stored, transaction.atomic():
        return _save_photo(item, actor, stored, caption, id or uuid.uuid7(), occurred_at)


def _save_photo(
    item: Item,
    actor: User,
    stored: StoredPhoto,
    caption: str,
    id: uuid.UUID,
    occurred_at: dt.datetime | None,
) -> ItemPhoto:
    Item.objects.select_for_update().get(pk=item.pk)  # two at once: each its own place
    photo = ItemPhoto.objects.create(
        id=id,
        item=item,
        image=stored.image,
        thumbnail=stored.thumbnail,
        aspect_ratio=stored.aspect_ratio,
        caption=caption,
        position=item.photos.count(),
    )
    _event(
        item,
        actor,
        ItemEvent.Type.PHOTO_ADDED,
        {"photo": str(photo.id), "caption": caption},
        occurred_at,
    )
    return photo


@transaction.atomic
def attach_photos(item: Item, actor: User, stored: Sequence[StoredPhoto]) -> list[ItemPhoto]:
    """Adds photos after the item's own, sharing their files instead of copying them:
    a long session has hundreds. One event covers them all. Removing such a photo
    removes the files, and the live app its moment (`apps.live.signals`)."""
    if not stored:
        return []
    first = item.photos.count()
    photos = ItemPhoto.objects.bulk_create(
        ItemPhoto(
            item=item,
            image=each.image,
            thumbnail=each.thumbnail,
            aspect_ratio=each.aspect_ratio,
            caption=each.caption[:300],
            position=first + index,
        )
        for index, each in enumerate(stored)
    )
    _event(
        item,
        actor,
        ItemEvent.Type.PHOTO_ADDED,
        {"photos": [str(photo.id) for photo in photos]},
    )
    return photos


@transaction.atomic
def update_photo(
    photo: ItemPhoto, actor: User, *, occurred_at: dt.datetime | None = None, **changes: Any
) -> ItemPhoto:
    """Caption, and/or position (0 = cover): the other photos shift to make room."""
    diff: dict[str, dict[str, Any]] = {}
    if "caption" in changes and changes["caption"] != photo.caption:
        diff["caption"] = {"old": photo.caption, "new": changes["caption"]}
        photo.caption = changes["caption"]
        photo.save(update_fields=["caption", "updated_at"])

    if "position" in changes:
        photos = list(photo.item.photos.select_for_update())
        old = next(i for i, p in enumerate(photos) if p.pk == photo.pk)
        new = max(0, min(changes["position"], len(photos) - 1))
        if new != old:
            photos.insert(new, photos.pop(old))
            _number(photos)
            diff["position"] = {"old": old, "new": new}
            photo.position = new

    if diff:
        _event(
            photo.item,
            actor,
            ItemEvent.Type.PHOTO_UPDATED,
            {"photo": str(photo.id), "changes": diff},
            occurred_at,
        )
    return photo


@transaction.atomic
def set_cover(
    item: Item,
    actor: User,
    stored: StoredPhoto,
    *,
    instead_of: str = "",
    occurred_at: dt.datetime | None = None,
) -> ItemPhoto:
    """A new picture as the cover: in the place of the one with the file `instead_of`, which is
    then the caller's to throw away, or besides the others when that isn't there."""
    photos = list(item.photos.select_for_update())
    old = next((i for i, p in enumerate(photos) if instead_of and p.image.name == instead_of), None)
    if old is None:
        photo = _save_photo(item, actor, stored, "", uuid.uuid7(), occurred_at)
        return update_photo(photo, actor, occurred_at=occurred_at, position=0)
    photo = photos.pop(old)
    photo.image, photo.thumbnail = stored.image, stored.thumbnail
    photo.aspect_ratio = stored.aspect_ratio
    photo.save(update_fields=["image", "thumbnail", "aspect_ratio", "updated_at"])
    _number([photo, *photos])
    changes = {"position": {"old": old, "new": 0}}
    _event(
        item,
        actor,
        ItemEvent.Type.PHOTO_UPDATED,
        {"photo": str(photo.id), "changes": changes},
        occurred_at,
    )
    return photo


def _number(photos: Sequence[ItemPhoto]) -> None:
    """Their places as they are here now: there can be hundreds."""
    now, moved = timezone.now(), []
    for index, photo in enumerate(photos):
        if photo.position != index:
            photo.position, photo.updated_at = index, now
            moved.append(photo)
    ItemPhoto.objects.bulk_update(moved, ["position", "updated_at"], batch_size=500)


@transaction.atomic
def remove_photo(photo: ItemPhoto, actor: User) -> None:
    item = photo.item
    _event(
        item,
        actor,
        ItemEvent.Type.PHOTO_REMOVED,
        {"photo": str(photo.id), "caption": photo.caption},
    )
    files = [photo.image.name, photo.thumbnail.name]
    photo.delete()
    _number(list(item.photos.select_for_update()))
    forget_files(files)


# ---------------------------------------------------------------------------- parts ----


@transaction.atomic
def add_part(
    item: Item,
    actor: User,
    *,
    name: str,
    per_unit: int = 1,
    id: uuid.UUID | None = None,
    occurred_at: dt.datetime | None = None,
) -> ItemPart:
    """Adds a design to a consumable. Purchases already made get its units too
    (every sheet bought carries the new design). An item counted as a whole can only
    be broken down before anything happened to its stock: its one part becomes the first
    design then, and keeps its id."""
    if item.kind != Item.Kind.CONSUMABLE:
        raise ValidationError({"name": [_("Only consumable items have designs.")]})
    item = Item.objects.select_for_update().get(pk=item.pk)
    parts = list(ItemPart.objects.select_for_update().filter(item=item))

    if len(parts) == 1 and parts[0].is_default:
        default = parts[0]
        if default.movements.exists():
            raise ValidationError(
                {"name": [_("This item is counted as a whole and already has stock history.")]}
            )
        default.name, default.per_unit, default.is_default = name, per_unit, False
        default.save(update_fields=["name", "per_unit", "is_default", "updated_at"])
        part = default
    else:
        part = ItemPart.objects.create(
            id=id or uuid.uuid7(), item=item, name=name, per_unit=per_unit, position=len(parts)
        )

    for lot in item.lots.all():
        _move(
            part,
            lot.units * per_unit,
            StockMovement.Reason.ACQUIRED,
            lot=lot,
            note="design added",
            occurred_at=occurred_at,
        )
    part.refresh_from_db()
    _event(
        item,
        actor,
        ItemEvent.Type.PART_ADDED,
        {"part": name, "per_unit": per_unit, "quantity": part.quantity},
        occurred_at,
    )
    _sync_status(item, actor, stock_added=part.quantity > 0, occurred_at=occurred_at)
    return part


@transaction.atomic
def rename_part(
    part: ItemPart, actor: User, *, name: str, occurred_at: dt.datetime | None = None
) -> ItemPart:
    if part.is_default:
        raise ValidationError({"name": [_("This item has no designs to rename.")]})
    if name != part.name:
        old, part.name = part.name, name
        part.save(update_fields=["name", "updated_at"])
        _event(
            part.item, actor, ItemEvent.Type.PART_RENAMED, {"old": old, "new": name}, occurred_at
        )
    return part


@transaction.atomic
def publish(
    item: Item,
    actor: User,
    *,
    occurred_at: dt.datetime | None = None,
    announce: bool = True,
) -> Item:
    """Finish a draft creation: it shows in the feed (if public) from now on.
    `announce=False` when the caller records its own activity (finishing a live session)."""
    item = Item.objects.select_for_update().get(pk=item.pk)
    if item.kind == Item.Kind.CREATION and item.published_at is None:
        item.published_at = occurred_at or timezone.now()
        item.save(update_fields=["published_at", "updated_at"])
        _event(
            item,
            actor,
            ItemEvent.Type.UPDATED,
            {"changes": {"published": {"old": False, "new": True}}},
            occurred_at,
        )
        if announce:
            activity.record(actor, Activity.Type.PUBLISHED, item, occurred_at=item.published_at)
    return item


# ----------------------------------------------------------------------- moderation ----


@transaction.atomic
def take_down(item: Item, moderator: User, *, reason: str = "") -> None:
    """Remove an item from everything public (feed, share page). The owner keeps it."""
    if item.taken_down_at is not None:
        return
    item.taken_down_at = timezone.now()
    item.save(update_fields=["taken_down_at", "updated_at"])
    _event(item, moderator, ItemEvent.Type.TAKEN_DOWN, {"reason": reason})
    # No actor: the owner learns that and why, not which moderator.
    notifications.notify(
        item.owner, Notification.Type.TAKEN_DOWN, item=item, payload={"reason": reason}
    )


# ---------------------------------------------------------------------- maintenance ----


def check_stock(*, fix: bool = False) -> list[dict[str, Any]]:
    """Compare every part's cached quantity with the sum of its stock movements (the
    ledger). Returns the mismatches; with `fix`, resets the cache to the ledger."""
    ledger = Coalesce(Sum("movements__delta"), 0)
    off = ItemPart.objects.order_by().annotate(ledger=ledger).exclude(quantity=F("ledger"))
    mismatches = []
    for part, cached, total in off.values_list("pk", "quantity", "ledger"):
        mismatches.append({"part": str(part), "cached": cached, "ledger": total})
        if fix:
            _fix_stock_cache(part)
    return mismatches


@transaction.atomic
def _fix_stock_cache(part_id: uuid.UUID) -> None:
    """Re-reads the ledger under the part's lock, so stock written since the overall
    comparison (a usage that just committed) isn't overwritten with a stale sum."""
    part = ItemPart.objects.select_for_update().get(pk=part_id)
    total = part.movements.aggregate(total=Sum("delta"))["total"] or 0
    if part.quantity != total:
        part.quantity = total
        part.save(update_fields=["quantity", "updated_at"])


@transaction.atomic
def erase_owner_data(owner: User) -> None:
    """Deletes the owner's whole collection, ledger included: the one exception to the
    append-only rule, for account erasure. Photo files go once the transaction commits."""
    items = Item.objects.filter(owner=owner)
    files = [
        name
        for pair in ItemPhoto.objects.filter(item__in=items).values_list("image", "thumbnail")
        for name in pair
    ]
    with connection.cursor() as cursor:
        cursor.execute("SET LOCAL collection.erasing = 'on'")  # see migration 0005
    StockMovement.objects.filter(part__item__in=items).delete()
    UsageReversal.objects.filter(usage__creation__in=items).delete()
    Usage.objects.filter(creation__in=items).delete()
    ItemEvent.objects.filter(item__in=items).delete()
    # Not one by one, for what looks at each: the live sessions they're in go as well.
    photos = ItemPhoto.objects.filter(item__in=items)
    photos._raw_delete(photos.db)
    Lot.objects.filter(item__in=items).delete()
    ItemPart.objects.filter(item__in=items).delete()
    UUIDTaggedItem.objects.filter(
        content_type=ContentType.objects.get_for_model(Item),
        object_id__in=items.values("id"),
    ).delete()
    items.delete()
    with connection.cursor() as cursor:
        cursor.execute("SET LOCAL collection.erasing = 'off'")
    forget_files(files)


# --------------------------------------------------------------------------- ledger ----


def _event(
    item: Item,
    actor: User,
    type: str,
    payload: dict[str, Any],
    occurred_at: dt.datetime | None = None,
    *,
    id: uuid.UUID | None = None,
) -> ItemEvent:
    return ItemEvent.objects.create(
        id=id or uuid.uuid7(),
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
