import pytest
from django.test import Client, override_settings


@pytest.mark.parametrize(
    ("path", "words"), [("/privacy/", "Deleting your account"), ("/terms/", "Be kind")]
)
@override_settings(LEGAL_OPERATOR="Snail & Co", SUPPORT_EMAIL="hello@example.com")
def test_anyone_can_read_the_legal_pages(path, words):
    response = Client().get(path)
    assert response.status_code == 200
    body = response.content.decode()
    for text in (words, "Snail &amp; Co", "mailto:hello@example.com", "2026"):
        assert text in body


def test_without_an_address_none_is_shown():
    assert "mailto:" not in Client().get("/privacy/").content.decode()
