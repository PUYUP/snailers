"""Local development settings."""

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
