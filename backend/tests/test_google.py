"""Continue with Google: the phone hands over an ID token made out to our client."""

import time

import jwt
import pytest
from allauth.account.models import EmailAddress
from allauth.socialaccount.models import SocialAccount
from cryptography.hazmat.primitives.asymmetric import rsa

from apps.users.models import User
from tests.factories import UserFactory

AUTH = "/_allauth/app/v1"
CLIENT = "123-web.apps.googleusercontent.com"
KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)


@pytest.fixture(autouse=True)
def google(settings, monkeypatch, db):
    settings.SOCIALACCOUNT_PROVIDERS = {
        "google": {
            **settings.SOCIALACCOUNT_PROVIDERS["google"],
            "APPS": [{"client_id": CLIENT, "secret": "", "key": ""}],
        }
    }
    # Google's certificates, without asking Google: only our key is one of them.
    monkeypatch.setattr(
        "allauth.socialaccount.internal.jwtkit.fetch_key",
        lambda *a, **k: ("RS256", KEY.public_key()),
    )


def _token(key=KEY, **claims) -> str:
    now = int(time.time())
    return jwt.encode(
        {
            "iss": "https://accounts.google.com",
            "aud": CLIENT,
            "sub": "1100",
            "email": "nala@example.com",
            "email_verified": True,
            "name": "Nala Putri",
            "given_name": "Nala",
            "picture": "https://example.com/nala.jpg",
            "iat": now,
            "exp": now + 3600,
        }
        | claims,
        key,
        algorithm="RS256",
        headers={"kid": "k1"},
    )


def _sign_in(api_client, token: str, client: str = CLIENT):
    return api_client.post(
        f"{AUTH}/auth/provider/token",
        {
            "provider": "google",
            "process": "login",
            "token": {"client_id": client, "id_token": token},
        },
        format="json",
    )


def test_a_new_person_is_in_at_once_and_only_the_address_is_kept(api_client):
    response = _sign_in(api_client, _token())

    assert response.status_code == 200, response.json()
    user = User.objects.get()
    assert (user.email, user.name, user.has_usable_password()) == ("nala@example.com", "", False)
    assert EmailAddress.objects.get(user=user).verified
    assert SocialAccount.objects.get(user=user).extra_data == {"email": "nala@example.com"}
    access = response.json()["meta"]["access_token"]
    me = api_client.get("/api/v1/users/me/", headers={"Authorization": f"Bearer {access}"})
    assert me.json()["has_password"] is False


def test_the_second_time_it_is_the_same_account_even_after_a_new_address(api_client):
    _sign_in(api_client, _token())
    response = _sign_in(api_client, _token(email="nala.putri@example.com"))

    assert response.status_code == 200
    assert User.objects.count() == 1


def test_it_opens_the_account_that_already_uses_the_address(api_client):
    UserFactory(email="nala@example.com", name="Nala")
    user = User.objects.get()

    response = _sign_in(api_client, _token())

    assert response.status_code == 200, response.json()
    user.refresh_from_db()
    assert User.objects.count() == 1
    assert SocialAccount.objects.get().user == user
    assert user.name == "Nala"
    assert user.has_usable_password()  # theirs, on an address they had verified


def test_a_password_set_by_someone_who_never_verified_the_address_is_wiped(api_client):
    UserFactory(email="nala@example.com", verified_email=False)
    user = User.objects.get()
    EmailAddress.objects.create(user=user, email=user.email, primary=True, verified=False)

    response = _sign_in(api_client, _token())

    assert response.status_code == 200, response.json()
    user.refresh_from_db()
    assert not user.has_usable_password()
    assert EmailAddress.objects.get(user=user).verified


def test_an_address_google_has_not_verified_opens_nothing(api_client):
    UserFactory(email="nala@example.com")

    response = _sign_in(api_client, _token(email_verified=False))

    assert response.status_code != 200
    assert not SocialAccount.objects.exists()


@pytest.mark.parametrize(
    "claims",
    [{"aud": "someone-else"}, {"iss": "https://evil.example"}, {"exp": 1}],
    ids=["another app's", "not Google's", "expired"],
)
def test_a_token_that_is_not_for_us_is_refused(api_client, claims):
    assert _sign_in(api_client, _token(**claims)).status_code == 400
    assert not User.objects.exists()


def test_a_forged_token_is_refused(api_client):
    forger = rsa.generate_private_key(public_exponent=65537, key_size=2048)

    assert _sign_in(api_client, _token(forger)).status_code == 400
    assert not User.objects.exists()


def test_without_a_client_id_nobody_gets_in(api_client, settings):
    settings.SOCIALACCOUNT_PROVIDERS = {"google": {"APPS": []}}

    assert _sign_in(api_client, _token()).status_code == 400


def test_deleting_an_account_without_a_password_takes_its_address(api_client):
    _sign_in(api_client, _token())
    api_client.force_authenticate(User.objects.get())
    delete = "/api/v1/users/me/delete/"

    assert api_client.post(delete, {"password": ""}).status_code == 400
    assert api_client.post(delete, {"email": "raka@example.com"}).status_code == 400
    assert api_client.post(delete, {"email": " Nala@example.com"}).status_code == 204
    assert not User.objects.exists()


def test_an_address_does_not_do_when_there_is_a_password(api_client, user):
    api_client.force_authenticate(user)

    assert api_client.post("/api/v1/users/me/delete/", {"email": user.email}).status_code == 400
