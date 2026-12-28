"""The first year of weekly themes. Later ones are made, and these changed, in the admin."""

import json
from pathlib import Path

from django.apps.registry import Apps
from django.db import migrations
from django.db.backends.base.schema import BaseDatabaseSchemaEditor

THEMES = Path(__file__).resolve().parent.parent / "challenges.json"


def add(apps: Apps, schema_editor: BaseDatabaseSchemaEditor) -> None:
    Challenge = apps.get_model("feed", "Challenge")
    for position, theme in enumerate(json.loads(THEMES.read_text(encoding="utf-8"))):
        Challenge.objects.get_or_create(
            tag=theme["tag"], defaults={"words": theme["words"], "position": position}
        )


class Migration(migrations.Migration):
    dependencies = [("feed", "0006_challenges")]

    operations = [migrations.RunPython(add, migrations.RunPython.noop)]
