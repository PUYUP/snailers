"""Production settings are imported in a clean interpreter, exactly like the container does."""

import os
import subprocess
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
PROBE = (
    "import django, json; django.setup(); from django.conf import settings as s; "
    "print(json.dumps({'debug': s.DEBUG, 'mailer': s.MAILERS['default']['BACKEND'], "
    "'hsts': s.SECURE_HSTS_SECONDS, 'ssl_redirect': s.SECURE_SSL_REDIRECT, "
    "'proxies': [s.ALLAUTH_TRUSTED_PROXY_COUNT, s.REST_FRAMEWORK['NUM_PROXIES']]}))"
)


def _run(**env: str) -> subprocess.CompletedProcess[str]:
    base = {
        "PATH": os.environ["PATH"],
        "DJANGO_SETTINGS_MODULE": "config.settings.production",
        "DJANGO_SECRET_KEY": "x",
        "JWT_PRIVATE_KEY": "x",
        "DATABASE_URL": "postgres://u@localhost/db",
        # Keep a developer's backend/.env from leaking into the probe.
        "DJANGO_ALLOWED_HOSTS": "",
        "DJANGO_DEBUG": "true",
    }
    return subprocess.run(  # noqa: S603
        [sys.executable, "-c", PROBE],
        cwd=BACKEND,
        env=base | env,
        capture_output=True,
        text=True,
        check=False,
    )


def test_production_requires_allowed_hosts():
    result = _run()
    assert result.returncode != 0
    assert "DJANGO_ALLOWED_HOSTS must be set" in result.stderr


def test_production_is_hardened():
    result = _run(DJANGO_ALLOWED_HOSTS="api.example.com")
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == (
        '{"debug": false, "mailer": "apps.core.mail.CeleryEmailBackend", '
        '"hsts": 31536000, "ssl_redirect": true, "proxies": [1, 1]}'
    )
