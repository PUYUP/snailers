"""End-to-end mobile auth flow against django-allauth headless (app client, JWT)."""

import re

import pytest
from django.core import mail

AUTH = "/_allauth/app/v1"
PASSWORD = "Sn4il-stamp-pw!"


def _code_from_last_email() -> str:
    body = str(mail.outbox[-1].body)
    match = re.search(r"^\s*([A-Z0-9]{4}-[A-Z0-9]{4})\s*$", body, re.MULTILINE)
    assert match, body
    return match.group(1)


@pytest.mark.django_db
def test_signup_verify_email_then_call_api(api_client):
    # 1. Signup -> pending email verification flow, session token issued.
    response = api_client.post(
        f"{AUTH}/auth/signup", {"email": "a@example.com", "password": PASSWORD}
    )
    assert response.status_code == 401
    body = response.json()
    assert {"id": "verify_email", "is_pending": True} in [
        {k: f.get(k) for k in ("id", "is_pending")} for f in body["data"]["flows"]
    ]
    session_token = body["meta"]["session_token"]

    # 2. Verify with the emailed code -> authenticated, JWT pair issued.
    response = api_client.post(
        f"{AUTH}/auth/email/verify",
        {"key": _code_from_last_email()},
        headers={"X-Session-Token": session_token},
    )
    assert response.status_code == 200, response.json()
    meta = response.json()["meta"]
    assert meta["is_authenticated"] is True
    access, refresh = meta["access_token"], meta["refresh_token"]

    # 3. The access token authenticates DRF endpoints.
    response = api_client.get("/api/v1/users/me/", headers={"Authorization": f"Bearer {access}"})
    assert response.status_code == 200
    assert response.json()["email"] == "a@example.com"

    # 4. Refresh rotates the refresh token.
    response = api_client.post(f"{AUTH}/tokens/refresh", {"refresh_token": refresh})
    assert response.status_code == 200
    data = response.json()["data"]
    assert data["access_token"]
    assert data["refresh_token"] != refresh


@pytest.mark.django_db
def test_login_with_verified_user(api_client, user):
    response = api_client.post(f"{AUTH}/auth/login", {"email": user.email, "password": PASSWORD})
    assert response.status_code == 200, response.json()
    assert response.json()["meta"]["access_token"]


@pytest.mark.django_db
def test_login_wrong_password(api_client, user):
    response = api_client.post(f"{AUTH}/auth/login", {"email": user.email, "password": "nope"})
    assert response.status_code == 400


def _start_password_reset(api_client, email: str) -> str:
    response = api_client.post(f"{AUTH}/auth/password/request", {"email": email})
    assert response.status_code == 401, response.json()
    flows = {f["id"]: f for f in response.json()["data"]["flows"]}
    assert flows["password_reset_by_code"]["is_pending"] is True
    return response.json()["meta"]["session_token"]


@pytest.mark.django_db
def test_password_reset_by_code_signs_in(api_client, user):
    session_token = _start_password_reset(api_client, user.email)
    code = _code_from_last_email()
    headers = {"X-Session-Token": session_token}

    # 1. Validate the code on its own (the app does this before asking for a password).
    response = api_client.get(
        f"{AUTH}/auth/password/reset", headers={**headers, "X-Password-Reset-Key": code}
    )
    assert response.status_code == 200, response.json()
    assert response.json()["data"]["user"]["email"] == user.email

    # 2. Set the new password -> signed in straight away (ACCOUNT_LOGIN_ON_PASSWORD_RESET).
    new_password = "N3w-snail-pw!"
    response = api_client.post(
        f"{AUTH}/auth/password/reset", {"key": code, "password": new_password}, headers=headers
    )
    assert response.status_code == 200, response.json()
    assert response.json()["meta"]["access_token"]

    # 3. Only the new password works from now on.
    response = api_client.post(f"{AUTH}/auth/login", {"email": user.email, "password": PASSWORD})
    assert response.status_code == 400
    response = api_client.post(
        f"{AUTH}/auth/login", {"email": user.email, "password": new_password}
    )
    assert response.status_code == 200, response.json()


@pytest.mark.django_db
def test_password_reset_wrong_codes_end_the_flow(api_client, user):
    headers = {"X-Session-Token": _start_password_reset(api_client, user.email)}

    for _ in range(3):
        response = api_client.get(
            f"{AUTH}/auth/password/reset", headers={**headers, "X-Password-Reset-Key": "XXXX-XXXX"}
        )
        assert response.status_code == 400
    # Out of attempts: the flow is gone and the app must request a new code.
    response = api_client.get(
        f"{AUTH}/auth/password/reset", headers={**headers, "X-Password-Reset-Key": "XXXX-XXXX"}
    )
    assert response.status_code == 409


@pytest.mark.django_db
def test_password_reset_unknown_email_is_indistinguishable(api_client):
    # allauth 65.22 answers 500 here; apps.users.api.auth_views.ResetPasswordView fixes it.
    headers = {"X-Session-Token": _start_password_reset(api_client, "nobody@example.com")}
    response = api_client.get(
        f"{AUTH}/auth/password/reset", headers={**headers, "X-Password-Reset-Key": "XXXX-XXXX"}
    )
    assert response.status_code == 400
    assert response.json()["errors"][0]["code"] == "incorrect_code"
    response = api_client.post(
        f"{AUTH}/auth/password/reset", {"key": "XXXX-XXXX", "password": PASSWORD}, headers=headers
    )
    assert response.status_code == 400
    assert response.json()["errors"][0]["code"] == "incorrect_code"


def test_emails_are_from_snailog_and_about_the_app(client, user):
    """Not Django's "example.com", and no browser window to type a code in."""
    signup = "/_allauth/app/v1/auth/signup"
    reset = "/_allauth/app/v1/auth/password/request"
    for path, data in [
        (signup, {"email": "new@test.dev", "password": "Sn4il-stamp-pw!"}),
        (signup, {"email": user.email, "password": "Sn4il-stamp-pw!"}),
        (reset, {"email": user.email}),
        (reset, {"email": "nobody@test.dev"}),
    ]:
        mail.outbox.clear()
        client.post(path, data, content_type="application/json")
        (message,) = mail.outbox
        assert isinstance(message, mail.EmailMultiAlternatives)
        text = str(message.body)
        html = "".join(str(content) for content, _ in message.alternatives)
        everything = str(message.subject) + text + html
        assert "snailog" in text
        assert "example.com" not in everything.replace(user.email, "")
        assert "browser" not in everything
        if "code" in str(message.subject):
            code = re.search(r"\b[A-Z0-9]{4}-[A-Z0-9]{4}\b", text)
            assert code
            assert code.group() in html
