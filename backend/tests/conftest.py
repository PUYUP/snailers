from typing import Any

import pytest
from django.core.cache import cache
from django.test import Client
from rest_framework.test import APIClient

from tests import contract
from tests.factories import UserFactory


@pytest.fixture(autouse=True)
def nothing_remembered():
    """What one test leaves in the cache isn't there for the next."""
    cache.clear()


@pytest.fixture(autouse=True)
def as_described(monkeypatch):
    """Whatever a test asks of the API, the answer is what the app was told to expect."""
    ask = Client.request

    def request(client: Client, **how: Any) -> Any:
        answer = ask(client, **how)
        assert not (wrong := contract.broken(answer)), wrong
        return answer

    monkeypatch.setattr(Client, "request", request)


@pytest.fixture
def api_client() -> APIClient:
    return APIClient()


@pytest.fixture
def user(db):
    return UserFactory()
