"""Consumables that already ran out are marked used up, as they would be today.

Since b9701dd a consumable's status follows its stock (`services._sync_status`), but
only from its next stock change on. This brings the ones that were already empty in
line: active, with stock history, and no unit left in any design. Items never counted
(no stock movements at all) are left alone, as the service would leave them.

Each gets the same history entry the service writes, so the app shows "All used up".
There is no way back: the history is append-only, and an item that is empty is used up
under either version of the code.
"""

from django.db import migrations
from django.db.models import Exists, OuterRef
from django.utils import timezone


def mark_used_up(apps, schema_editor):
    Item = apps.get_model("collection", "Item")
    ItemPart = apps.get_model("collection", "ItemPart")
    ItemEvent = apps.get_model("collection", "ItemEvent")
    StockMovement = apps.get_model("collection", "StockMovement")

    empty = (
        Item.objects.filter(kind="consumable", status="active")
        .filter(Exists(StockMovement.objects.filter(part__item=OuterRef("pk"))))
        .exclude(Exists(ItemPart.objects.filter(item=OuterRef("pk"), quantity__gt=0)))
        .select_for_update()
    )
    now = timezone.now()
    items = list(empty.only("id", "owner_id"))
    ItemEvent.objects.bulk_create(
        ItemEvent(
            item_id=item.pk,
            actor_id=item.owner_id,
            type="updated",
            payload={
                "automatic": True,
                "changes": {"status": {"old": "active", "new": "used_up"}},
            },
            occurred_at=now,
        )
        for item in items
    )
    Item.objects.filter(pk__in=[item.pk for item in items]).update(
        status="used_up", updated_at=now
    )


class Migration(migrations.Migration):
    dependencies = [("collection", "0009_photo_aspect_ratio")]

    operations = [migrations.RunPython(mark_used_up, migrations.RunPython.noop)]
