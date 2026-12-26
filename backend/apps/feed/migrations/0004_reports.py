import django.db.models.deletion
from django.conf import settings
from django.db import migrations, models


def whose(apps, schema_editor):
    """Reports from before had only the item."""
    Report = apps.get_model("feed", "Report")
    for report in Report.objects.select_related("item"):
        report.person_id = report.item.owner_id
        report.subject = report.item.name[:200]
        if report.resolved_at:
            report.outcome = "removed" if report.item.taken_down_at else "kept"
        report.save(update_fields=["person", "subject", "outcome"])


class Migration(migrations.Migration):
    # Filling a column and closing it can't share a transaction in Postgres.
    atomic = False

    dependencies = [
        ("feed", "0003_stickers"),
        ("collection", "0015_drawer"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.AddField(
            "report",
            "person",
            models.ForeignKey(
                null=True,
                help_text="Who was reported, or whose item.",
                on_delete=django.db.models.deletion.CASCADE,
                related_name="reported",
                to=settings.AUTH_USER_MODEL,
            ),
        ),
        migrations.AddField(
            "report", "subject", models.CharField(max_length=200, default=""), preserve_default=False
        ),
        migrations.AddField(
            "report",
            "outcome",
            models.CharField(
                blank=True, max_length=8, choices=[("removed", "Removed"), ("kept", "Kept")]
            , default=""),
            preserve_default=False,
        ),
        migrations.RunPython(whose, migrations.RunPython.noop),
        migrations.AlterField(
            "report",
            "person",
            models.ForeignKey(
                help_text="Who was reported, or whose item.",
                on_delete=django.db.models.deletion.CASCADE,
                related_name="reported",
                to=settings.AUTH_USER_MODEL,
            ),
        ),
        migrations.AlterField(
            model_name='report',
            name='item',
            field=models.ForeignKey(blank=True, null=True, on_delete=django.db.models.deletion.CASCADE, related_name='reports', to='collection.item'),
        ),
        migrations.AlterField(
            model_name='report',
            name='reason',
            field=models.CharField(choices=[('unmarked_sensitive', 'Unmarked Sensitive'), ('spam', 'Spam'), ('harassment', 'Harassment'), ('stolen', 'Stolen'), ('impersonation', 'Impersonation'), ('child_safety', 'Child Safety'), ('other', 'Other')], max_length=24),
        ),
        migrations.AddIndex(
            model_name='report',
            index=models.Index(fields=['user', '-created_at'], name='feed_report_user_id_4175ff_idx'),
        ),
    ]
