"""Every page of the admin opens: its lists, and the form of each model with its inlines."""

import pytest
from django.contrib import admin
from django.urls import reverse

from apps.users.models import User
from tests.test_notifications import ana, creation  # noqa: F401

MODELS = sorted(admin.site._registry, key=lambda model: model._meta.label)


@pytest.fixture
def boss(db):
    return User.objects.create_superuser(email="boss@example.com", password="Sn4il-stamp-pw!")


@pytest.mark.parametrize("model", MODELS, ids=lambda model: model._meta.label)
def test_the_list_and_the_form_of_each_model(model, boss, client, rf):
    client.force_login(boss)
    meta = model._meta
    page = client.get(reverse(f"admin:{meta.app_label}_{meta.model_name}_changelist"))
    assert page.status_code == 200
    request = rf.get("/")
    request.user = boss
    model_admin = admin.site._registry[model]
    model_admin.get_form(request, model(), change=True)
    list(model_admin.get_formsets_with_inlines(request, model()))


def test_an_item_with_its_history(ana, boss, client):  # noqa: F811
    page = creation(ana, "Tuesday page")
    client.force_login(boss)
    answer = client.get(reverse("admin:collection_item_change", args=[page["id"]]))
    assert answer.status_code == 200
    assert "Tuesday page" in answer.content.decode()


def test_passwords_of_the_admin_cannot_be_guessed(boss, client, settings):
    settings.ALLAUTH_TRUSTED_PROXY_COUNT = 1
    login = reverse("admin:login")

    def guess(password: str, address: str) -> bool:
        sent = {"username": boss.email, "password": password}
        client.post(login, sent, headers={"X-Forwarded-For": address})
        return "_auth_user_id" in client.session

    assert guess("Sn4il-stamp-pw!", "1.1.1.1")
    client.logout()
    assert not any(guess(f"wrong {n}", "1.1.1.1") for n in range(10))
    assert not guess("Sn4il-stamp-pw!", "1.1.1.1")  # from there no more, for a while
    assert guess("Sn4il-stamp-pw!", "2.2.2.2")
