"""
Who may see what's for chosen people only, and the circles someone chooses from.

A circle is only there to choose faster: choosing one puts the people in it on the list of
that one thing. Who joins the circle later doesn't see what was shared before, and who
leaves it goes on seeing what they were let in to.
"""

import uuid

from django.conf import settings
from django.db import models

from apps.collection.models import Item

MOST_GUESTS = 500  # of one thing


class Guest(models.Model):
    """Someone let in to one thing that's for chosen people, or who asked to be. Kept while
    it's for somebody else (`Item.visibility`), for when it's for them again."""

    class State(models.TextChoices):
        IN = "in"
        ASKED = "asked"
        OUT = "out"  # not let in, or taken off again: they can't ask once more

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    # No index of its own: the constraint starts with it.
    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="guests", db_index=False)
    person = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="guest_of", db_index=False
    )
    state = models.CharField(max_length=8, choices=State.choices)
    # When they asked, or were chosen.
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["item", "person"], name="people_guest_once")]
        indexes = [models.Index(fields=["person", "state", "item"], name="people_guest_of")]

    def __str__(self) -> str:
        return f"{self.person_id} {self.state} {self.item_id}"


class Circle(models.Model):
    """People someone chooses together: "Saturday journal club". Nobody else knows of it."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="circles"
    )
    name = models.CharField(max_length=60)
    people = models.ManyToManyField(
        settings.AUTH_USER_MODEL, related_name="+", through="CircleMember"
    )
    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self) -> str:
        return self.name


class CircleMember(models.Model):
    circle = models.ForeignKey(
        Circle, on_delete=models.CASCADE, related_name="members", db_index=False
    )
    person = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="in_circles"
    )

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["circle", "person"], name="people_member_once")
        ]

    def __str__(self) -> str:
        return f"{self.person_id} in {self.circle_id}"
