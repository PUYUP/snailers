from pathlib import Path

import pytest
import yaml
from django.conf import settings
from rest_framework.reverse import reverse

from config.api_urls import VERSIONS
from tests.test_users import _bearer

SWAGGER_PARSER = (
    Path(__file__).resolve().parents[2] / "mobile/packages/snailstamp_api/swagger_parser.yaml"
)


@pytest.mark.django_db
def test_version_comes_from_url_namespace(api_client, user):
    response = api_client.get("/api/v1/users/me/", headers=_bearer(user))
    assert response.status_code == 200
    request = response.renderer_context["request"]
    assert request.version == "v1"
    # Reversing inside a request stays within the caller's version.
    assert reverse("users:me", request=request) == "http://testserver/api/v1/users/me/"


@pytest.mark.django_db
def test_unknown_version_is_404(api_client, user):
    assert api_client.get("/api/v999/users/me/", headers=_bearer(user)).status_code == 404


def test_routed_versions_match_allowed_versions():
    """A routed but not allowed version would 404 at runtime; the reverse is unreachable."""
    assert tuple(VERSIONS) == tuple(settings.REST_FRAMEWORK["ALLOWED_VERSIONS"])


def test_every_version_has_a_dart_client():
    inputs = yaml.safe_load(SWAGGER_PARSER.read_text())["inputs"]
    for version in VERSIONS:
        key = f"api_{version}"
        assert key in inputs, f"add `{key}` to {SWAGGER_PARSER.name}"
        assert inputs[key]["schema_path"].endswith(f"openapi/api.{version}.yaml")
