"""The app's language in what the server says: errors, the inbox, pushes and emails."""

import ast
import gettext
import json
import re
from pathlib import Path
from unittest import mock

import pytest
from django.conf import settings
from django.core import mail
from django.utils import translation

from tests.test_notifications import (  # noqa: F401
    FEED,
    NOTIFICATIONS,
    ana,
    budi,
    call,
    creation,
    fcm,
)

ID = {"Accept-Language": "id"}


PLACE = re.compile(r"%\(\w+\)s")


@pytest.mark.parametrize("language", [code for code, _ in settings.LANGUAGES if code != "en"])
def test_everything_said_to_the_app_is_there_in_each_language(language):
    said: set[str] = set()
    for file in Path(settings.BASE_DIR, "apps").rglob("*.py"):
        for node in ast.walk(ast.parse(file.read_text())):
            if (
                isinstance(node, ast.Call)
                and getattr(node.func, "id", "") in ("_", "gettext_noop")
                and isinstance(node.args[0], ast.Constant)
            ):
                said.add(str(node.args[0].value))
    templates = Path(settings.BASE_DIR, "templates")
    for file in [
        *(templates / "account/email").iterdir(),
        *(file for name in ("web", "feed", "collection") for file in (templates / name).iterdir()),
    ]:
        text = file.read_text()
        said.update(re.findall(r'{% translate "(.*?)" %}', text))
        for block in re.findall(
            r"{% blocktranslate(?: with [^%]*)? %}(.*?){% endblocktranslate %}", text, re.S
        ):
            said.add(re.sub(r"{{ (\w+) }}", r"%(\1)s", block))
    assert len(said) > 100
    # Read from the list itself: Django has words of its own for some of them, like "Active".
    list_ = Path(settings.BASE_DIR, "locale", translation.to_locale(language))
    with (list_ / "LC_MESSAGES/django.mo").open("rb") as mo:
        ours = gettext.GNUTranslations(mo)
    missing = object()
    assert not [text for text in said if ours._catalog.get(text, missing) is missing]  # type: ignore[attr-defined]
    for text in said:
        assert sorted(PLACE.findall(ours.gettext(text))) == sorted(PLACE.findall(text))
    with translation.override(language):
        assert translation.gettext("Someone is waiting") != "Someone is waiting"


@pytest.mark.django_db
def test_errors_and_the_inbox_are_in_the_language_of_the_app(ana, budi):  # noqa: F811
    page = creation(ana, "Tuesday page")
    call(budi, "post", f"{FEED}/{page['id']}/like/")
    inbox = f"{NOTIFICATIONS}/"
    assert "Budi liked" in ana.get(inbox).json()["results"][0]["text"]
    assert "Budi menyukai “Tuesday page”" in ana.get(inbox, headers=ID).json()["results"][0]["text"]
    # What we don't speak is English; and so are the legal pages, whatever the browser prefers.
    dutch = ana.get(inbox, headers={"Accept-Language": "nl"})
    assert "Budi liked" in dutch.json()["results"][0]["text"]
    assert "Privacy" in ana.get("/privacy/", headers=ID).content.decode()


@pytest.mark.django_db
def test_each_phone_is_pushed_in_its_own_language(
    ana,  # noqa: F811
    budi,  # noqa: F811
    fcm,  # noqa: F811
    django_capture_on_commit_callbacks,
):
    devices = f"{NOTIFICATIONS}/devices/"
    ana.post(devices, {"token": "old", "platform": "android"})
    ana.post(devices, {"token": "new", "platform": "android"}, headers=ID)
    # As the app names them.
    for token, language in (("taipei", "zh-Hant"), ("rio", "pt-BR")):
        ana.post(
            devices,
            {"token": token, "platform": "android"},
            headers={"Accept-Language": language},
        )
    page = creation(ana, "Tuesday page")
    sent: dict[str, str] = {}

    def fake_post(url: str, data: bytes, headers: dict[str, str]) -> dict[str, object]:
        if "oauth2" in url:
            return {"access_token": "tok", "expires_in": 3600}
        message = json.loads(data)["message"]
        sent[message["token"]] = message["notification"]["body"]
        return {}

    with (
        mock.patch("apps.notifications.push._post", side_effect=fake_post),
        django_capture_on_commit_callbacks(execute=True),
    ):
        call(budi, "post", f"{FEED}/{page['id']}/like/")
    assert sent == {
        "old": "Budi liked “Tuesday page”",
        "new": "Budi menyukai “Tuesday page”",
        "taipei": "Budi 對“Tuesday page”按讚",
        "rio": "Budi curtiu “Tuesday page”",
    }


@pytest.mark.django_db
def test_the_code_to_sign_up_comes_in_the_language_of_the_app(api_client):
    api_client.post(
        "/_allauth/app/v1/auth/signup",
        {"email": "a@example.com", "password": "Sn4il-stamp-pw!"},
        headers=ID,
    )
    [sent] = mail.outbox
    assert "Kode pendaftaranmu" in sent.subject
    assert "Selamat datang di snailog!" in sent.body
    [(html, _kind)] = sent.alternatives  # type: ignore[attr-defined]
    assert '<html lang="id">' in html
    assert "Ketik kode ini di app" in html
