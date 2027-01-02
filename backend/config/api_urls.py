"""
Versioned REST API routing (DRF NamespaceVersioning).

Each app keeps its REST API in `apps/<app>/api/`:

    api/urls.py        VERSIONS = {"v1": "apps.<app>.api.v1.urls", ...}
    api/v1/urls.py     URL patterns of v1 (with that version's views, serializers, ...)
    api/v2/urls.py     ...

Every published version is mounted at `api/<version>/` under the URL namespace
`<version>`; DRF reads `request.version` from that namespace. Rules:

- Versions are immutable contracts for installed mobile builds. Additive, backward
  compatible changes (new endpoints, new response fields) go into the current version.
- A breaking change gets a new version: add `api/v2/` to the apps that change (start
  from a copy of v1), point `"v2"` of the other apps at their v1 module, then add "v2"
  to PUBLISHED below *and* to REST_FRAMEWORK["ALLOWED_VERSIONS"] (a test enforces they
  match) and run `make sync`: openapi/api.v2.yaml and its Dart client are generated.
- Always build URLs with `rest_framework.reverse.reverse("users:me", request=request)`:
  it resolves within the caller's version namespace.
"""

from importlib import import_module

from django.conf import settings
from django.urls import URLPattern, URLResolver, include, path
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView

# Apps with a REST API (`apps/<app>/api/urls.py`), and the versions this deployment serves.
API_APPS = (
    "apps.core",
    "apps.users",
    "apps.collection",
    "apps.comments",
    "apps.people",
    "apps.feed",
    "apps.live",
    "apps.modules",
    "apps.activity",
    "apps.home",
    "apps.stats",
    "apps.notifications",
    "apps.pro",
    "apps.journal",
    "apps.sound",
    "apps.video",
    "apps.export",
)
PUBLISHED = ("v1",)


def app_versions(app: str) -> dict[str, str]:
    """`VERSIONS` of an app's `api/urls.py`: version -> URL module."""
    return import_module(f"{app}.api.urls").VERSIONS


def _routes(version: str) -> list[URLPattern | URLResolver]:
    return [
        path("", include(app_versions(app)[version]))
        for app in API_APPS
        if version in app_versions(app)
    ]


VERSIONS: dict[str, list[URLPattern | URLResolver]] = {
    version: _routes(version) for version in PUBLISHED
}


def _docs() -> list[URLPattern | URLResolver]:
    # Inside the version namespace, so request.version selects the matching schema.
    return [
        path("schema/", SpectacularAPIView.as_view(), name="schema"),
        path("docs/", SpectacularSwaggerView.as_view(url_name="schema"), name="docs"),
    ]


urlpatterns: list[URLPattern | URLResolver] = [
    path(
        f"{version}/",
        include(([*patterns, *(_docs() if settings.DEBUG else [])], "api"), namespace=version),
    )
    for version, patterns in VERSIONS.items()
]
