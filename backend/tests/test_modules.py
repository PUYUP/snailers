"""Hobby modules: the list on home, hiding one, and everything scoped to its module."""

import pytest
from rest_framework.test import APIClient

from apps.collection.models import Item
from tests.test_feed import COLLECTION, FEED, call, client_for, creation, feed_names

MODULES = "/api/v1/modules"
LIVE = "/api/v1/live"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


def move_to(item: dict, module: str) -> None:
    """Only journaling is open, so other hobbies' items are put there directly."""
    Item.objects.filter(pk=item["id"]).update(module=module)


@pytest.mark.django_db
def test_every_hobby_is_listed_and_only_journaling_is_open(ana):
    modules = call(ana, "get", f"{MODULES}/")
    assert [(m["slug"], m["status"]) for m in modules] == [
        ("journaling", "available"),
        ("stop_motion", "coming_soon"),
        ("spot_post", "coming_soon"),
        ("bonsai", "coming_soon"),
        ("fishing", "coming_soon"),
    ]
    assert modules[4]["name"] == "Fishing"
    assert "hidden" not in modules[0]


@pytest.mark.django_db
def test_items_are_journaling_by_default_and_only_open_hobbies_take_new_ones(ana):
    page = call(ana, "post", f"{COLLECTION}/items/", {"kind": "creation", "name": "Page"}, 201)
    assert page["module"] == "journaling"
    error = call(
        ana,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "durable", "name": "Rod", "module": "fishing"},
        400,
    )
    assert error["module"] == ["Fishing isn't open yet."]


@pytest.mark.django_db
def test_inventory_and_hashtags_can_be_narrowed_to_one_hobby(ana):
    washi = call(
        ana,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "consumable", "name": "Washi", "tags": ["blue"]},
        201,
    )
    rod = call(
        ana,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "durable", "name": "Rod", "tags": ["blue"]},
        201,
    )
    move_to(rod, "fishing")

    def names(query: str) -> list[str]:
        return [i["name"] for i in call(ana, "get", f"{COLLECTION}/items/{query}")["results"]]

    assert names("?module=fishing") == ["Rod"]
    assert names("?module=journaling&inventory=true") == ["Washi"]
    assert sorted(names("")) == ["Rod", "Washi"]
    assert call(ana, "get", f"{COLLECTION}/items/count/?module=fishing")["count"] == 1
    tags = call(ana, "get", f"{COLLECTION}/tags/?module=journaling")
    assert tags == [{"name": "blue", "item_count": 1}]
    assert washi["module"] == "journaling"


@pytest.mark.django_db
def test_materials_come_from_the_same_hobby_as_the_creation(ana):
    page = call(ana, "post", f"{COLLECTION}/items/", {"kind": "creation", "name": "Page"}, 201)
    rod = call(ana, "post", f"{COLLECTION}/items/", {"kind": "durable", "name": "Rod"}, 201)
    move_to(rod, "fishing")
    error = call(
        ana, "post", f"{COLLECTION}/usages/", {"creation": page["id"], "material": rod["id"]}, 400
    )
    assert "another hobby" in error["material"][0]


@pytest.mark.django_db
def test_each_hobby_has_its_own_feed_and_live_list(ana, budi):
    creation(ana, "Tuesday page")
    catch = creation(ana, "Morning tilapia")
    move_to(catch, "fishing")

    assert feed_names(budi, "?module=journaling") == ["Tuesday page"]
    assert feed_names(budi, "?module=fishing") == ["Morning tilapia"]
    card = call(budi, "get", f"{FEED}/?module=fishing")["results"][0]
    assert card["module"] == "fishing"
    call(budi, "get", f"{FEED}/?module=knitting", status=400)

    session = call(ana, "post", f"{LIVE}/", {"name": "Wednesday page", "visibility": "public"}, 201)
    assert session["module"] == "journaling"
    assert [s["name"] for s in call(budi, "get", f"{LIVE}/?module=journaling")] == [
        "Wednesday page"
    ]
    assert call(budi, "get", f"{LIVE}/?module=fishing") == []
