"""Local development settings."""

from corsheaders.defaults import default_headers

from .base import *

DEBUG = True
ALLOWED_HOSTS = ["*"]  # emulators/devices on the LAN hit the dev server by IP

# Browsable API + session auth for poking at endpoints from a browser.
REST_FRAMEWORK["DEFAULT_RENDERER_CLASSES"] = [
    "rest_framework.renderers.JSONRenderer",
    "rest_framework.renderers.BrowsableAPIRenderer",
]
REST_FRAMEWORK["DEFAULT_AUTHENTICATION_CLASSES"] = [
    *REST_FRAMEWORK["DEFAULT_AUTHENTICATION_CLASSES"],
    "rest_framework.authentication.SessionAuthentication",
]
REST_FRAMEWORK["DEFAULT_THROTTLE_CLASSES"] = []

HEADLESS_SERVE_SPECIFICATION = True

# `make run-web`: the Flutter web build runs on another localhost port, so the
# browser needs CORS for the API, auth and (signed) media URLs.
CORS_ALLOWED_ORIGIN_REGEXES = [r"^http://(localhost|127\.0\.0\.1)(:\d+)?$"]
CORS_URLS_REGEX = r"^/(api|_allauth|media)/.*$"
CORS_ALLOW_HEADERS = (*default_headers, "x-session-token", "x-password-reset-key")
