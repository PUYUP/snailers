import pytest
from allauth.headless.tokens.strategies.jwt.internal import create_access_token
from django.contrib.sessions.backends.db import SessionStore

ME = "/api/v1/users/me/"


def _bearer(user) -> dict[str, str]:
    session = SessionStore()
    session.create()
    return {"Authorization": f"Bearer {create_access_token(user, session, {})}"}


@pytest.mark.django_db
def test_me_requires_auth(api_client):
    assert api_client.get(ME).status_code == 401


@pytest.mark.django_db
def test_me_invalid_token(api_client):
    assert api_client.get(ME, headers={"Authorization": "Bearer garbage"}).status_code == 401


@pytest.mark.django_db
def test_me_get_and_patch(api_client, user):
    headers = _bearer(user)
    response = api_client.get(ME, headers=headers)
    assert response.status_code == 200
    assert set(response.json()) == {"id", "email", "name", "date_joined", "has_password"}

    response = api_client.patch(ME, {"name": "Shelly", "email": "x@evil.test"}, headers=headers)
    assert response.status_code == 200
    user.refresh_from_db()
    assert user.name == "Shelly"
    assert user.email != "x@evil.test"  # read-only
