"""Let account erasure delete ledger rows; everything else stays append-only.

Erasing an account (the owner's right to have their data deleted) must remove its
ledger too. The trigger now lets a DELETE through only when the transaction set
`collection.erasing = 'on'` (SET LOCAL, so it ends with the transaction); only
`services.erase_owner_data` does that. UPDATE is still always rejected.
"""

from django.db import migrations

FUNCTION = """
CREATE OR REPLACE FUNCTION collection_reject_ledger_change() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'DELETE' AND current_setting('collection.erasing', true) = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION '% is append-only: % is not allowed', TG_TABLE_NAME, TG_OP
        USING ERRCODE = 'restrict_violation';
END;
$$ LANGUAGE plpgsql;
"""

PREVIOUS = """
CREATE OR REPLACE FUNCTION collection_reject_ledger_change() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION '% is append-only: % is not allowed', TG_TABLE_NAME, TG_OP
        USING ERRCODE = 'restrict_violation';
END;
$$ LANGUAGE plpgsql;
"""


class Migration(migrations.Migration):
    dependencies = [("collection", "0004_photo_thumbnail_part_events")]

    operations = [migrations.RunSQL(sql=FUNCTION, reverse_sql=PREVIOUS)]
