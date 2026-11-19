"""
Guards the backend <-> mobile contract: the committed specs in /openapi must be exactly what
the code generates, for every API version. If this fails, run `make sync` and commit the
result (it also regenerates the Dart client).
"""

from io import StringIO
from pathlib import Path

import pytest
from django.core.management import call_command

OPENAPI_DIR = Path(__file__).resolve().parents[2] / "openapi"


@pytest.mark.django_db
def test_committed_specs_are_up_to_date(tmp_path):
    call_command("export_openapi", "--dir", str(tmp_path), stdout=StringIO())

    generated = {p.name: p.read_text() for p in tmp_path.glob("*.yaml")}
    committed = {p.name: p.read_text() for p in OPENAPI_DIR.glob("*.yaml")}

    assert sorted(generated) == sorted(committed), "spec files differ: run `make sync`"
    for name, content in generated.items():
        assert content == committed[name], f"openapi/{name} is stale: run `make sync`"
