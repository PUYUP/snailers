import pytest


def test_liveness(client):
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


@pytest.mark.django_db
def test_readiness(client):
    response = client.get("/readyz")
    assert response.status_code == 200
    assert response.json()["checks"] == {"database": "ok", "cache": "ok"}


def test_celery_email_backend_delivers_via_transport(settings):
    from django.core import mail
    from django.core.mail import EmailMultiAlternatives

    settings.MAILERS = {
        "default": {
            "BACKEND": "apps.core.mail.CeleryEmailBackend",
            "OPTIONS": {"transport": "out"},
        },
        "out": {"BACKEND": "django.core.mail.backends.locmem.EmailBackend"},
    }
    message = EmailMultiAlternatives("Hi", "text", "from@example.com", ["to@example.com"])
    message.attach_alternative("<p>html</p>", "text/html")
    message.attach("a.bin", b"\x00payload", "application/octet-stream")
    assert message.send() == 1

    [sent] = mail.outbox
    assert isinstance(sent, EmailMultiAlternatives)
    assert sent.subject == "Hi"
    assert sent.alternatives[0][1] == "text/html"
    assert sent.attachments[0][1] == b"\x00payload"


@pytest.mark.django_db
@pytest.mark.parametrize("path", ["/healthz", "/readyz"])
def test_probes_ignore_allowed_hosts_and_ssl_redirect(client, settings, path):
    """Container/LB probes use the container IP as Host and plain HTTP."""
    settings.ALLOWED_HOSTS = ["api.example.com"]
    settings.SECURE_SSL_REDIRECT = True
    response = client.get(path, HTTP_HOST="10.0.3.7:8000")
    assert response.status_code == 200


def test_other_paths_still_enforce_allowed_hosts(client, settings):
    settings.ALLOWED_HOSTS = ["api.example.com"]
    assert client.get("/api/v1/users/me/", HTTP_HOST="10.0.3.7:8000").status_code == 400
