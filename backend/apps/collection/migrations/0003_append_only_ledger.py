"""Make the ledger tables append-only at the database level.

Application code never updates or deletes ledger rows, but that alone doesn't stop the
admin, a shell or a future migration from doing it. These triggers do: any UPDATE or
DELETE raises. Corrections are new, compensating rows.
"""

from django.db import migrations

LEDGER_TABLES = (
    "collection_itemevent",
    "collection_stockmovement",
    "collection_usage",
    "collection_usagereversal",
)

FUNCTION = """
CREATE OR REPLACE FUNCTION collection_reject_ledger_change() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION '% is append-only: % is not allowed', TG_TABLE_NAME, TG_OP
        USING ERRCODE = 'restrict_violation';
END;
$$ LANGUAGE plpgsql;
"""


def _trigger(table: str) -> str:
    return (
        f"CREATE TRIGGER {table}_append_only BEFORE UPDATE OR DELETE ON {table} "
        "FOR EACH ROW EXECUTE FUNCTION collection_reject_ledger_change();"
    )


class Migration(migrations.Migration):
    dependencies = [("collection", "0002_initial")]

    operations = [
        migrations.RunSQL(
            sql=[FUNCTION, *(_trigger(t) for t in LEDGER_TABLES)],
            reverse_sql=[
                *(f"DROP TRIGGER IF EXISTS {t}_append_only ON {t};" for t in LEDGER_TABLES),
                "DROP FUNCTION IF EXISTS collection_reject_ledger_change();",
            ],
        ),
    ]
