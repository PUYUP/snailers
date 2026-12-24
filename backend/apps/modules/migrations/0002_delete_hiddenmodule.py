"""Hobbies are separate apps now, so there is no hobby grid to hide one from."""

from django.db import migrations


class Migration(migrations.Migration):
    dependencies = [("modules", "0001_initial")]

    operations = [migrations.DeleteModel(name="HiddenModule")]
