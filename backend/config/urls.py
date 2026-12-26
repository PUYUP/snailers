from allauth.headless.constants import Client
from django.conf import settings
from django.contrib import admin
from django.urls import URLPattern, URLResolver, include, path

from apps.collection.views import public_item_page
from apps.core import legal
from apps.core.media import protected_media
from apps.core.uploads import receive
from apps.feed.web import maker_page
from apps.users.api.auth_views import ResetPasswordView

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
    # Private uploads behind signed, expiring URLs (local disk only; S3 presigns itself).
    path("media/<str:token>/", protected_media, name="protected_media"),
    # Where the app puts a photo when there's no bucket (local disk only).
    path("media/incoming/<str:token>/", receive, name="receive_upload"),
    # Share links of unlisted/public items.
    path("privacy/", legal.privacy, name="privacy"),
    path("terms/", legal.terms, name="terms"),
    # A maker's page, if they turned it on; snailog.com/journal/@handle shows it.
    path("u/<slug:hobby>/<str:handle>/", maker_page, name="maker_page"),
    path("s/<uuid:pk>/", public_item_page, name="public_item_page"),
]
