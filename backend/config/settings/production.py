"""Production settings. Fails fast on missing/unsafe configuration."""

import sentry_sdk
from sentry_sdk.integrations.celery import CeleryIntegration
from sentry_sdk.integrations.django import DjangoIntegration

from .base import *

DEBUG = False
if not ALLOWED_HOSTS:
    raise RuntimeError("DJANGO_ALLOWED_HOSTS must be set in production")

# --- HTTPS / security headers (TLS terminates at the load balancer) ---
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
USE_X_FORWARDED_HOST = env.bool("DJANGO_USE_X_FORWARDED_HOST", default=True)
SECURE_SSL_REDIRECT = env.bool("DJANGO_SECURE_SSL_REDIRECT", default=True)
SECURE_HSTS_SECONDS = env.int("DJANGO_SECURE_HSTS_SECONDS", default=60 * 60 * 24 * 365)
SECURE_HSTS_INCLUDE_SUBDOMAINS = env.bool("DJANGO_SECURE_HSTS_INCLUDE_SUBDOMAINS", default=True)
SECURE_HSTS_PRELOAD = env.bool("DJANGO_SECURE_HSTS_PRELOAD", default=False)
# Preload is opt-in (hard to undo once browsers ship the list); don't fail `check --deploy` on it.
SILENCED_SYSTEM_CHECKS = [] if SECURE_HSTS_PRELOAD else ["security.W021"]
SECURE_CONTENT_TYPE_NOSNIFF = True
SECURE_REFERRER_POLICY = "same-origin"
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True
SESSION_COOKIE_HTTPONLY = True
X_FRAME_OPTIONS = "DENY"

# --- Who is asking ---
# So many proxies of ours stand in front (Caddy). Without it the limits on signing in would
# count all people together, as they all come from the proxy; with a number that's too high
# anybody can say they're somebody else.
PROXIES = env.int("DJANGO_PROXIES", default=1)
ALLAUTH_TRUSTED_PROXY_COUNT = PROXIES
REST_FRAMEWORK["NUM_PROXIES"] = PROXIES

# --- Email is sent from Celery so requests never block on SMTP ---
MAILERS = {
    "default": {"BACKEND": "apps.core.mail.CeleryEmailBackend", "OPTIONS": {"transport": "smtp"}},
    "smtp": SMTP_MAILER,
}

# --- Logging: structured JSON for log aggregation ---
LOGGING["handlers"]["console"]["formatter"] = env.str("LOG_FORMAT", default="json")

# --- Error tracking ---
if SENTRY_DSN := env.str("SENTRY_DSN", default=""):
    sentry_sdk.init(
        dsn=SENTRY_DSN,
        environment=env.str("SENTRY_ENVIRONMENT", default="production"),
        release=env.str("APP_RELEASE", default=None),
        integrations=[DjangoIntegration(), CeleryIntegration()],
        traces_sample_rate=env.float("SENTRY_TRACES_SAMPLE_RATE", default=0.05),
        send_default_pii=False,
    )
