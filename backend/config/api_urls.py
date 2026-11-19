"""
Versioned REST API routing (DRF NamespaceVersioning).

Every version is mounted at `api/<version>/` under the URL namespace `<version>`; DRF reads
`request.version` from that namespace. Rules:

- Versions are immutable contracts for installed mobile builds. Additive, backward
  compatible changes (new endpoints, new response fields) go into the current version.
- A breaking change gets a new version. Start it as a copy of the previous one and swap
  only what changes, e.g.

      V2 = [
          path("users/", include("apps.users.urls_v2")),  # changed
          *[p for p in V1 if p is not USERS],            # everything else unchanged
      ]

  or keep one urls module and branch in the view on `self.request.version`.
- Register the version in VERSIONS below *and* in REST_FRAMEWORK["ALLOWED_VERSIONS"]
  (a test enforces they match), then run `make sync`: openapi/api.<version>.yaml and its
  Dart client are generated automatically.
- Always build URLs with `rest_framework.reverse.reverse("users:me", request=request)`:
  it resolves within the caller's version namespace.
"""

from django.conf import settings
from django.urls import URLPattern, URLResolver, include, path
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView

USERS = path("users/", include("apps.users.urls"))
COLLECTION = path("collection/", include("apps.collection.urls"))
PUBLIC = path("public/", include("apps.collection.public_urls"))

V1: list[URLPattern | URLResolver] = [
    USERS,
    COLLECTION,
    PUBLIC,
]

VERSIONS: dict[str, list[URLPattern | URLResolver]] = {
    "v1": V1,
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
