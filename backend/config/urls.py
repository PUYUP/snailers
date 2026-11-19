from allauth.headless.constants import Client
from django.conf import settings
from django.contrib import admin
from django.urls import URLPattern, URLResolver, include, path

from apps.users.auth_views import ResetPasswordView

urlpatterns: list[URLPattern | URLResolver] = [
    # Overrides one allauth endpoint; must come before the include below.
    path(
        "_allauth/app/v1/auth/password/reset",
        ResetPasswordView.as_api_view(client=Client.APP),
    ),
    path("_allauth/", include("allauth.headless.urls")),
    # /api/<version>/... - see config/api_urls.py (DRF NamespaceVersioning).
    path("api/", include("config.api_urls")),
    path(settings.ADMIN_URL, admin.site.urls),
]
