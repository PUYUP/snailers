"""What each session took, once and for all: until now it was added up again each time."""

import datetime as dt
from itertools import pairwise

from django.db import migrations

LONGEST_PAUSE = dt.timedelta(minutes=30)


def measure(apps, schema_editor):
    LiveSession = apps.get_model("live", "LiveSession")
    LiveUpdate = apps.get_model("live", "LiveUpdate")
    Usage = apps.get_model("collection", "Usage")
    ended = LiveSession.objects.filter(ended_at__isnull=False, minutes__isnull=True)
    for session in ended.only("pk", "creation_id", "started_at", "ended_at").iterator():
        moments = [
            *LiveUpdate.objects.filter(session=session).values_list("created_at", flat=True),
            *Usage.objects.filter(creation=session.creation_id).values_list(
                "occurred_at", flat=True
            ),
        ]
        start, end = session.started_at, session.ended_at
        during = sorted(at for at in moments if start < at < end)
        spent = (min(b - a, LONGEST_PAUSE) for a, b in pairwise([start, *during, end]))
        minutes = sum(spent, dt.timedelta()).total_seconds() / 60
        LiveSession.objects.filter(pk=session.pk).update(minutes=minutes)


class Migration(migrations.Migration):
    dependencies = [
        ("live", "0007_minutes_of_a_session"),
        ("collection", "0017_fewer_indexes"),
    ]

    operations = [migrations.RunPython(measure, migrations.RunPython.noop)]
