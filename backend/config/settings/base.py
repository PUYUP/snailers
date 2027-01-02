"""
Base settings shared by every environment.

All environment-specific values are read from environment variables (12-factor).
See `.env.example` for the full list.
"""

from datetime import timedelta
from pathlib import Path
from typing import Any

import environ
from botocore.config import Config
from celery.schedules import crontab
from corsheaders.defaults import default_headers

BASE_DIR = Path(__file__).resolve().parent.parent.parent

env = environ.Env()
# A local .env is only a developer convenience; real deployments inject env vars.
environ.Env.read_env(BASE_DIR / ".env", overwrite=False)

# --------------------------------------------------------------------------------------
# Core
# --------------------------------------------------------------------------------------
SECRET_KEY = env.str("DJANGO_SECRET_KEY")
DEBUG = env.bool("DJANGO_DEBUG", default=False)
ALLOWED_HOSTS: list[str] = env.list("DJANGO_ALLOWED_HOSTS", default=[])

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
ASGI_APPLICATION = "config.asgi.application"

LANGUAGE_CODE = "en"
LANGUAGES = [  # those of the app
    ("en", "English"),
    ("id", "Indonesia"),
    ("ms", "Melayu"),
    ("ja", "日本語"),
    ("ko", "한국어"),
    ("zh-hant", "繁體中文"),
    ("th", "ไทย"),
    ("de", "Deutsch"),
    ("fr", "Français"),
    ("es", "Español"),
    ("pt-br", "Português"),
    ("it", "Italiano"),
    ("pl", "Polski"),
]
LOCALE_PATHS = [BASE_DIR / "locale"]
TIME_ZONE = "UTC"
USE_I18N = True
USE_TZ = True

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"
AUTH_USER_MODEL = "users.User"
SITE_ID = 1
# Keep the admin off the default path in production.
ADMIN_URL = env.str("DJANGO_ADMIN_URL", default="admin/")

DJANGO_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "django.contrib.sites",
]
THIRD_PARTY_APPS = [
    "django.contrib.postgres",
    "rest_framework",
    "django_filters",
    "drf_spectacular",
    "corsheaders",
    "taggit",
    "allauth",
    "allauth.account",
    "allauth.socialaccount",
    "allauth.socialaccount.providers.google",
    "allauth.headless",
]
LOCAL_APPS = [
    "apps.core",
    "apps.users",
    "apps.pro",
    "apps.collection",
    "apps.feed",
    "apps.comments",
    "apps.people",
    "apps.live",
    "apps.modules",
    "apps.activity",
    "apps.home",
    "apps.stats",
    "apps.notifications",
    "apps.journal",
    "apps.sound",
    "apps.video",
    "apps.export",
]
INSTALLED_APPS = DJANGO_APPS + THIRD_PARTY_APPS + LOCAL_APPS

MIDDLEWARE = [
    "apps.core.middleware.HealthCheckMiddleware",  # first: bypasses ALLOWED_HOSTS/SSL
    "apps.core.middleware.NoNullsMiddleware",
    "django.middleware.security.SecurityMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "corsheaders.middleware.CorsMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "apps.core.middleware.AppLanguageMiddleware",
    "apps.core.middleware.OnceMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
    "allauth.account.middleware.AccountMiddleware",
]

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [BASE_DIR / "templates"],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

# --------------------------------------------------------------------------------------
# Database (PostgreSQL only)
# --------------------------------------------------------------------------------------
DATABASES = {"default": env.db("DATABASE_URL")}
DATABASES["default"]["ATOMIC_REQUESTS"] = False
DATABASES["default"]["CONN_HEALTH_CHECKS"] = True
if env.bool("DB_POOL", default=False):
    # In-process psycopg pool. Mutually exclusive with persistent connections.
    DATABASES["default"]["CONN_MAX_AGE"] = 0
    DATABASES["default"]["OPTIONS"] = {
        "pool": {
            "min_size": env.int("DB_POOL_MIN_SIZE", default=2),
            "max_size": env.int("DB_POOL_MAX_SIZE", default=10),
            "timeout": env.int("DB_POOL_TIMEOUT", default=10),
        }
    }
else:
    DATABASES["default"]["CONN_MAX_AGE"] = env.int("DB_CONN_MAX_AGE", default=60)
# Required when running behind PgBouncer in transaction pooling mode.
DATABASES["default"]["DISABLE_SERVER_SIDE_CURSORS"] = env.bool("DB_PGBOUNCER", default=False)

# --------------------------------------------------------------------------------------
# Cache & sessions (Redis)
# --------------------------------------------------------------------------------------
REDIS_URL = env.str("REDIS_URL", default="redis://localhost:6379/0")
CACHES = {
    "default": {
        "BACKEND": "django.core.cache.backends.redis.RedisCache",
        "LOCATION": REDIS_URL,
        "KEY_PREFIX": "snailog",
        "TIMEOUT": 300,
    }
}
# Read when a phone renews its tokens, not with every request: Redis needn't hold them too.
SESSION_ENGINE = "django.contrib.sessions.backends.db"


# Live sessions in real time (apps/live/realtime.py): groups of WebSockets, across
# every `realtime` replica, through Redis.
CHANNEL_LAYERS = {
    "default": {
        "BACKEND": "channels_redis.core.RedisChannelLayer",
        # A socket timeout well above channels-redis' 5 s blocking read: redis-py's own
        # 5 s default races it and kills idle watchers with TimeoutError.
        "CONFIG": {"hosts": [{"address": REDIS_URL, "socket_timeout": 30}]},
    }
}

# --------------------------------------------------------------------------------------
# Auth
# --------------------------------------------------------------------------------------
AUTHENTICATION_BACKENDS = [
    "django.contrib.auth.backends.ModelBackend",
    "allauth.account.auth_backends.AuthenticationBackend",
]
AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator"},
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

# django-allauth: email-only accounts, code-based flows (no deep links needed on mobile).
ACCOUNT_USER_MODEL_USERNAME_FIELD = None
ACCOUNT_LOGIN_METHODS = {"email"}
ACCOUNT_SIGNUP_FIELDS = ["email*", "password1*"]
ACCOUNT_UNIQUE_EMAIL = True
ACCOUNT_EMAIL_VERIFICATION = env.str("ACCOUNT_EMAIL_VERIFICATION", default="mandatory")
ACCOUNT_EMAIL_VERIFICATION_BY_CODE_ENABLED = True
ACCOUNT_PASSWORD_RESET_BY_CODE_ENABLED = True
ACCOUNT_LOGIN_ON_EMAIL_CONFIRMATION = True
ACCOUNT_LOGIN_ON_PASSWORD_RESET = True  # reset by emailed code proves ownership
ACCOUNT_PRESERVE_USERNAME_CASING = False
ACCOUNT_RATE_LIMITS: dict[str, str] | bool = {
    "login_failed": "10/m/ip,5/5m/key",
    "signup": "20/m/ip",
    "confirm_email": "1/3m/key",
    "reset_password": "20/m/ip,5/m/key",
}
ACCOUNT_ADAPTER = "apps.users.adapters.AccountAdapter"
ACCOUNT_EMAIL_SUBJECT_PREFIX = "[snailog] "

# Continue with Google: the phone gets an ID token from Google, made out to this client (the
# "Web application" OAuth client), and hands it to allauth's provider/token endpoint.
# Empty: nobody can sign in that way. It is not a secret, and there is none to configure.
GOOGLE_CLIENT_ID = env.str("GOOGLE_CLIENT_ID", default="")
SOCIALACCOUNT_ADAPTER = "apps.users.adapters.SocialAccountAdapter"
SOCIALACCOUNT_PROVIDERS = {
    "google": {
        "APPS": [{"client_id": GOOGLE_CLIENT_ID, "secret": "", "key": ""}]
        if GOOGLE_CLIENT_ID
        else [],
        # Google has checked the address, so it opens the account that already uses it. A
        # password somebody set without ever verifying that address is wiped by allauth.
        "EMAIL_AUTHENTICATION": True,
    }
}
SOCIALACCOUNT_EMAIL_AUTHENTICATION_AUTO_CONNECT = True

# django-allauth headless: API-only, mobile ("app") client, stateless JWT access tokens.
HEADLESS_ONLY = True
HEADLESS_CLIENTS = ("app",)
HEADLESS_TOKEN_STRATEGY = "apps.users.tokens.PhoneTokenStrategy"  # noqa: S105
HEADLESS_JWT_ALGORITHM = "RS256"
HEADLESS_JWT_PRIVATE_KEY = env.str("JWT_PRIVATE_KEY", multiline=True)
HEADLESS_JWT_ACCESS_TOKEN_EXPIRES_IN = int(
    timedelta(minutes=env.int("JWT_ACCESS_TOKEN_MINUTES", default=5)).total_seconds()
)
HEADLESS_JWT_REFRESH_TOKEN_EXPIRES_IN = int(
    # Someone who leaves their journal alone for a season is still signed in.
    timedelta(days=env.int("JWT_REFRESH_TOKEN_DAYS", default=180)).total_seconds()
)
HEADLESS_JWT_ROTATE_REFRESH_TOKEN = True  # apps/users/tokens.py
# Stateless validation scales horizontally (no DB hit per request); keep access tokens short.
HEADLESS_JWT_STATEFUL_VALIDATION_ENABLED = env.bool("JWT_STATEFUL_VALIDATION", default=False)
HEADLESS_SERVE_SPECIFICATION = DEBUG
# Required by allauth even with code-based flows; points at the app's deep-link handler.
HEADLESS_FRONTEND_URLS = {
    "account_confirm_email": env.str(
        "FRONTEND_URL_CONFIRM_EMAIL", default="snailog://account/verify-email/{key}"
    ),
    "account_reset_password_from_key": env.str(
        "FRONTEND_URL_RESET_PASSWORD", default="snailog://account/password/reset/{key}"
    ),
    "account_signup": env.str("FRONTEND_URL_SIGNUP", default="snailog://account/signup"),
    # Looked up for emails to an address with or without an account; ours don't link there.
    "account_reset_password": "https://snailog.com/",
}

# --------------------------------------------------------------------------------------
# Django REST framework & OpenAPI
# --------------------------------------------------------------------------------------
REST_FRAMEWORK: dict[str, Any] = {
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "apps.core.api.authentication.AccountAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.IsAuthenticated"],
    "DEFAULT_RENDERER_CLASSES": ["rest_framework.renderers.JSONRenderer"],
    "DEFAULT_PARSER_CLASSES": ["apps.core.api.parsers.JSONParser"],
    "EXCEPTION_HANDLER": "apps.core.api.errors.handle",
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    # URL namespace == version (`/api/v1/` -> namespace "v1"); see config/api_urls.py.
    # No DEFAULT_VERSION on purpose: an unversioned DRF view gets request.version=None
    # instead of silently claiming to be v1, and is left out of every published spec.
    "DEFAULT_VERSIONING_CLASS": "rest_framework.versioning.NamespaceVersioning",
    "ALLOWED_VERSIONS": ("v1",),
    "DEFAULT_VERSION": None,
    "DEFAULT_PAGINATION_CLASS": "apps.core.api.pagination.CursorPagination",
    "PAGE_SIZE": 20,
    "DEFAULT_FILTER_BACKENDS": [
        "django_filters.rest_framework.DjangoFilterBackend",
        "rest_framework.filters.OrderingFilter",
    ],
    "DEFAULT_THROTTLE_CLASSES": [
        "rest_framework.throttling.AnonRateThrottle",
        "rest_framework.throttling.UserRateThrottle",
    ],
    "DEFAULT_THROTTLE_RATES": {
        "anon": env.str("THROTTLE_ANON", default="60/min"),
        "user": env.str("THROTTLE_USER", default="600/min"),
        "delete_account": "5/hour",
        "comments": "20/min",
        "comments_in_a_day": "500/day",
        "live_stickers": "90/min",
        "find_people": "60/min",
        "asks": "30/hour",
        "live_videos": "20/hour",
        "pro_refresh": "30/hour",
        "reports": "30/hour",
    },
    "TEST_REQUEST_DEFAULT_FORMAT": "json",
}

SPECTACULAR_SETTINGS = {
    "TITLE": "snailog API",
    "DESCRIPTION": (
        "Domain REST API. Authentication flows (signup, login, token refresh) live in the "
        "separate allauth headless spec (`openapi/auth.yaml`)."
    ),
    # One document per API version (`--api-version`); info.version becomes e.g. "v1".
    "VERSION": None,
    "SERVE_INCLUDE_SCHEMA": False,
    "SCHEMA_PATH_PREFIX": r"/api/v[0-9]+",
    # Separate request/response components -> clean, strongly typed generated clients.
    "COMPONENT_SPLIT_REQUEST": True,
    "COMPONENT_NO_READ_ONLY_REQUIRED": False,
    "ENUM_ADD_EXPLICIT_BLANK_NULL_CHOICE": False,
    "SORT_OPERATIONS": True,
    # Stable enum names in the generated clients when several fields share a name.
    "ENUM_NAME_OVERRIDES": {
        "KindEnum": "apps.collection.models.Item.Kind",
        "TimelineKindEnum": "apps.live.api.v1.serializers.TimelineKind",
        "ModuleEnum": "apps.modules.registry.Module",
        "ActivityTypeEnum": "apps.activity.models.Activity.Type",
        "NotificationTypeEnum": "apps.notifications.models.Notification.Type",
        "TypeEnum": "apps.collection.models.ItemEvent.Type",
        "ModuleStatusEnum": "apps.modules.registry.Status",
        "StickerEnum": "apps.feed.models.Sticker.Kind",
        "VideoStateEnum": "apps.live.api.v1.serializers.VideoState",
        "ReportReasonEnum": "apps.feed.models.Report.Reason",
        "ReportStateEnum": "apps.feed.api.v1.serializers.ReportState",
        "MadeKindEnum": "apps.journal.models.Made.Kind",
        "ReportAboutEnum": "apps.feed.api.v1.serializers.ReportAbout",
        "StatusEnum": "apps.collection.models.Item.Status",
        "WhoCommentsEnum": "apps.users.models.WhoComments",
        "VisibilityEnum": "apps.collection.models.Item.Visibility",
        "DoorStateEnum": "apps.people.services.STATES",
        "SoundKindEnum": "apps.sound.models.Kind",
        "SoundHeardEnum": "apps.sound.models.Share.Heard",
    },
    "POSTPROCESSING_HOOKS": [
        "drf_spectacular.hooks.postprocess_schema_enums",
        "apps.core.api.schema.mark_response_fields_required",
        "apps.core.api.schema.keep_plain_lists_plain",
    ],
}

# --------------------------------------------------------------------------------------
# CORS (the mobile app does not need CORS; this is for future web clients)
# --------------------------------------------------------------------------------------
CORS_ALLOWED_ORIGINS: list[str] = env.list("CORS_ALLOWED_ORIGINS", default=[])
# Each hobby's app says which it is (apps/modules/clients.py).
CORS_ALLOW_HEADERS: tuple[str, ...] = (
    *default_headers,
    "x-snailog-app",
    "idempotency-key",
)
CORS_URLS_REGEX = r"^/(api|_allauth)/.*$"
CSRF_TRUSTED_ORIGINS: list[str] = env.list("CSRF_TRUSTED_ORIGINS", default=[])

# --------------------------------------------------------------------------------------
# Static files
# --------------------------------------------------------------------------------------
STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
# Public pages of shared items ("/s/<id>/") when there is no SITE_URL. Empty: built from
# the request's host.
PUBLIC_BASE_URL = env.str("PUBLIC_BASE_URL", default="")
# The website, where makers' pages and shared items are (/journal/@handle, /journal/p/<id>,
# which site/worker.js passes on to this server). Empty: they are on this server's own address.
SITE_URL = env.str("SITE_URL", default="")
# The hobbies whose app is public on Google Play ("journaling,…"): their pages lead there.
ON_GOOGLE_PLAY = env.list("ON_GOOGLE_PLAY", default=[])

# Who runs this and how to reach them, on /privacy/ and /terms/.
LEGAL_OPERATOR = env.str("LEGAL_OPERATOR", default="") or "The snailog team"
SUPPORT_EMAIL = env.str("SUPPORT_EMAIL", default="")

# Off: everyone has everything, and nothing is held back for snailog PRO (`apps.pro`).
PRO_ON_SALE = env.bool("PRO_ON_SALE", default=False)
# PRO + Recording too, once the stores sell it.
SOUND_ON_SALE = env.bool("SOUND_ON_SALE", default=False)
# RevenueCat, which tells who has bought it: its secret API key, and the Authorization header
# it sends with every event (one we make up).
REVENUECAT_SECRET_KEY = env.str("REVENUECAT_SECRET_KEY", default="")
REVENUECAT_WEBHOOK_AUTH = env.str("REVENUECAT_WEBHOOK_AUTH", default="")

# Hashtags (django-taggit): "#Washi" and "washi" are the same tag.
TAGGIT_CASE_INSENSITIVE = True

# User uploads (collection photos) are private: random names, served only through signed,
# expiring URLs (apps/core/media.py). Locally they live on disk; set MEDIA_S3_BUCKET to use
# S3-compatible object storage (AWS S3, Cloudflare R2, MinIO), which presigns its URLs.
MEDIA_URL = "media/"
MEDIA_ROOT = BASE_DIR / "media"
MEDIA_S3_BUCKET = env.str("MEDIA_S3_BUCKET", default="")
MEDIA_SIGNED_BY_STORAGE = bool(MEDIA_S3_BUCKET)
# Without the newer checksums: R2 doesn't know them all, and an address for the app must not
# ask for one it can't make. Now and then a call is never answered (2 January 2027: 54 seconds):
# it's made again while the app, which waits 30 seconds, is still there. The longest a copy
# took was 4 seconds, for 30 MB.
MEDIA_CLIENT_CONFIG = Config(
    connect_timeout=5,
    read_timeout=20,
    retries={"mode": "standard", "total_max_attempts": 3},
    tcp_keepalive=True,
    signature_version="s3v4",
    request_checksum_calculation="when_required",
    response_checksum_validation="when_required",
)
_media_storage: dict[str, Any] = (
    {
        "BACKEND": "storages.backends.s3.S3Storage",
        "OPTIONS": {
            "bucket_name": MEDIA_S3_BUCKET,
            "endpoint_url": env.str("MEDIA_S3_ENDPOINT_URL", default="") or None,
            "region_name": env.str("MEDIA_S3_REGION", default="") or None,
            "access_key": env.str("MEDIA_S3_ACCESS_KEY_ID", default="") or None,
            "secret_key": env.str("MEDIA_S3_SECRET_ACCESS_KEY", default="") or None,
            "default_acl": "private",
            "querystring_auth": True,  # presigned, expiring URLs
            "querystring_expire": 6 * 60 * 60,
            "file_overwrite": False,
            "client_config": MEDIA_CLIENT_CONFIG,
        },
    }
    if MEDIA_S3_BUCKET
    else {"BACKEND": "django.core.files.storage.FileSystemStorage"}
)
# Nightly copies of the database (apps/core/backups.py). A bucket of its own; where it is and
# its keys are the photos' unless said otherwise.
BACKUP_S3: dict[str, str | None] = {
    "bucket": env.str("BACKUP_S3_BUCKET", default=""),
    **{
        name: env.str(f"BACKUP_S3_{key}", default="")
        or env.str(f"MEDIA_S3_{key}", default="")
        or None
        for name, key in {
            "endpoint_url": "ENDPOINT_URL",
            "region_name": "REGION",
            "access_key": "ACCESS_KEY_ID",
            "secret_key": "SECRET_ACCESS_KEY",
        }.items()
    },
}
STORAGES = {
    "default": _media_storage,
    "staticfiles": {"BACKEND": "whitenoise.storage.CompressedManifestStaticFilesStorage"},
}


# Push notifications (apps/notifications/push.py): the Firebase service-account key file,
# whole, as one value. Empty: no push; notifications still show in the app.
FCM_SERVICE_ACCOUNT_JSON = env.str("FCM_SERVICE_ACCOUNT_JSON", default="")

# --------------------------------------------------------------------------------------
# Email
# --------------------------------------------------------------------------------------
# Django 6.1 MAILERS. EMAIL_URL: smtp://user:pass@host:587/?tls=True | consolemail://
_email = env.email_url("EMAIL_URL", default="smtp://localhost:1025")
SMTP_MAILER: dict[str, Any] = {"BACKEND": _email["EMAIL_BACKEND"]}
if _email["EMAIL_BACKEND"].endswith("smtp.EmailBackend"):
    SMTP_MAILER["OPTIONS"] = {
        key: value
        for key, value in {
            "host": _email.get("EMAIL_HOST"),
            "port": _email.get("EMAIL_PORT"),
            "username": _email.get("EMAIL_HOST_USER") or None,
            "password": _email.get("EMAIL_HOST_PASSWORD") or None,
            "use_tls": _email.get("EMAIL_USE_TLS"),
            "use_ssl": _email.get("EMAIL_USE_SSL"),
            "timeout": env.int("EMAIL_TIMEOUT", default=10),
        }.items()
        if value is not None
    }
MAILERS = {"default": SMTP_MAILER}
DEFAULT_FROM_EMAIL = env.str("DEFAULT_FROM_EMAIL", default="snailog <no-reply@localhost>")
SERVER_EMAIL = DEFAULT_FROM_EMAIL

# --------------------------------------------------------------------------------------
# Celery
# --------------------------------------------------------------------------------------
CELERY_BROKER_URL = env.str("CELERY_BROKER_URL", default=REDIS_URL)
CELERY_RESULT_BACKEND = None
CELERY_TASK_IGNORE_RESULT = True
CELERY_TASK_ACKS_LATE = True
CELERY_TASK_REJECT_ON_WORKER_LOST = True
CELERY_WORKER_PREFETCH_MULTIPLIER = 1
CELERY_TASK_TIME_LIMIT = 300
CELERY_TASK_SOFT_TIME_LIMIT = 240
CELERY_BROKER_CONNECTION_RETRY_ON_STARTUP = True
CELERY_BROKER_TRANSPORT_OPTIONS = {"visibility_timeout": 3600}
CELERY_TIMEZONE = TIME_ZONE
# Drawing a video takes a while, and sign-in codes mustn't wait for it.
CELERY_TASK_ROUTES = {"apps.live.tasks.make_video": {"queue": "videos"}}
CELERY_BEAT_SCHEDULE = {
    # Stock caches must equal their ledger; logs (and repairs) any drift.
    "collection-check-stock": {
        "task": "apps.collection.tasks.check_stock",
        "schedule": crontab(hour=3, minute=17),
    },
    # Pictures of shown pages as they were before (apps/journal/services.py).
    "journal-forget-old-names": {
        "task": "apps.journal.tasks.forget_old_names",
        "schedule": crontab(hour=3, minute=31),
    },
    # Pages and journals that were thrown away long ago (apps/journal/services.py).
    "journal-empty-bins": {
        "task": "apps.journal.tasks.empty_bins",
        "schedule": crontab(hour=3, minute=43),
    },
    # Recordings nobody came for (apps/sound/handovers.py).
    "sound-forget-handovers": {
        "task": "apps.sound.tasks.forget_handovers",
        "schedule": crontab(hour=3, minute=37),
    },
    # Sign-ins that ended.
    "users-clear-sessions": {
        "task": "apps.users.tasks.clear_sessions",
        "schedule": crontab(hour=3, minute=43),
    },
    # A copy of the database, off this server (apps/core/backups.py).
    "core-back-up-database": {
        "task": "apps.core.tasks.back_up_database",
        "schedule": crontab(hour="2,8,14,20", minute=7),
    },
    # "Your live starts in a few minutes" (apps/live/plans.py).
    "live-tell-makers": {
        "task": "apps.live.tasks.tell_makers",
        "schedule": crontab(minute="*/5"),
    },
    # Our own word, where it's evening (apps/notifications/reminders.py).
    "notifications-remind": {
        "task": "apps.notifications.tasks.remind",
        "schedule": crontab(minute=8),
    },
    # At the hour each chose themselves (apps/notifications/writing.py).
    "notifications-time-to-write": {
        "task": "apps.notifications.tasks.time_to_write",
        "schedule": crontab(),
    },
    # Renewals we weren't told about (apps/pro/store.py).
    "pro-check-ended": {
        "task": "apps.pro.tasks.check_ended",
        "schedule": crontab(minute=23),
    },
}

# --------------------------------------------------------------------------------------
# Logging
# --------------------------------------------------------------------------------------
LOG_LEVEL = env.str("LOG_LEVEL", default="INFO")
LOGGING: dict[str, Any] = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {
        "console": {"format": "%(asctime)s %(levelname)-8s %(name)s: %(message)s"},
        "json": {"()": "apps.core.jsonlog.JSONFormatter"},
    },
    "handlers": {
        "console": {
            "class": "logging.StreamHandler",
            "formatter": env.str("LOG_FORMAT", default="console"),
        },
    },
    "root": {"handlers": ["console"], "level": LOG_LEVEL},
    "loggers": {
        "django.db.backends": {"level": "WARNING"},
        "django.security": {"level": "INFO"},
    },
}
