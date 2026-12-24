"""Fill the stream with what happened before it existed, so feeds don't start empty.

Every live session went live once; every published creation was published, either on
its own or by finishing its live session (one activity, not two). Visibility is read from
the items when the stream is read, so private and draft items can be included here.
"""

from django.db import migrations


def backfill(apps, schema_editor):
    Activity = apps.get_model("activity", "Activity")
    Item = apps.get_model("collection", "Item")
    LiveSession = apps.get_model("live", "LiveSession")

    rows = []
    finished_live = {}
    for session in LiveSession.objects.select_related("creation").iterator():
        rows.append(
            Activity(
                actor_id=session.owner_id,
                module=session.creation.module,
                type="went_live",
                item_id=session.creation_id,
                live_session_id=session.pk,
                occurred_at=session.started_at,
            )
        )
        if session.finished:
            finished_live[session.creation_id] = session
    for item in Item.objects.filter(kind="creation", published_at__isnull=False).iterator():
        session = finished_live.get(item.pk)
        rows.append(
            Activity(
                actor_id=item.owner_id,
                module=item.module,
                type="finished_live" if session else "published",
                item_id=item.pk,
                live_session_id=session.pk if session else None,
                occurred_at=item.published_at,
            )
        )
    Activity.objects.bulk_create(rows, batch_size=500)


class Migration(migrations.Migration):
    dependencies = [
        ("activity", "0001_initial"),
        ("collection", "0011_item_module"),
        ("live", "0002_photo_aspect_ratio"),
    ]

    operations = [migrations.RunPython(backfill, migrations.RunPython.noop)]
