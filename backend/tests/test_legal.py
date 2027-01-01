import pytest
from django.test import Client, override_settings

from apps.core import legal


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


def test_privacy_tells_of_recordings_and_the_planner_once_the_app_has_them(monkeypatch):
    def page() -> str:
        return Client().get("/privacy/").content.decode()

    new = ("Your planner", "Your recordings", "never hear")
    assert not any(words in page() for words in new)
    monkeypatch.setattr("apps.core.legal.DIGITAL_OUT", True)
    told = page()
    assert all(words in told for words in new)
    assert "and video" in told.split("Your recordings")[1].split("</li>")[0]


def test_privacy_goes_ahead_of_the_app_on_its_own(monkeypatch):
    assert not legal.tells_of("privacy")["digital"]
    monkeypatch.setattr(legal, "PRIVACY_OUT", True)
    assert legal.tells_of("privacy") == {"digital": True, "video": True}
    for page in ("", "help", "terms"):
        assert legal.tells_of(page) == {"digital": False, "video": False}
    assert "Your planner" in Client().get("/privacy/").content.decode()
