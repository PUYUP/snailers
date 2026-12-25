from django.db import migrations


def name_it(apps, schema_editor):
    """Emails and the admin say who we are; Django's own answer is "example.com"."""
    apps.get_model("sites", "Site").objects.update_or_create(
        pk=1, defaults={"domain": "snailog.com", "name": "snailog"}
    )


class Migration(migrations.Migration):
    dependencies = [("core", "0001_initial"), ("sites", "0002_alter_domain_unique")]

    operations = [migrations.RunPython(name_it, migrations.RunPython.noop)]
