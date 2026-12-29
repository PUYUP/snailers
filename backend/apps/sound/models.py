"""The sound of someone at their journal (docs/sound.md)."""

from django.conf import settings
from django.db import models


class Handover(models.Model):
    """A recording on its way from the phone that listened to the one with the pictures. It's
    here only until it got there; the row stays a while longer, so the first phone knows it
    can let go of its own."""

    id = models.UUIDField(primary_key=True)  # the phone that recorded it made it
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    room = models.UUIDField(help_text="The recording it's part of, by the main phone.")
    began = models.BigIntegerField()  # milliseconds since 1970, by the clock of the main phone
    ms = models.PositiveIntegerField()
    total = models.PositiveSmallIntegerField(help_text="How many there are of this room.")
    levels = models.BinaryField()  # how loud it was, twice a second
    file = models.FileField(blank=True, help_text="Empty once it's taken.")
    size = models.PositiveIntegerField()
    created_at = models.DateTimeField(auto_now_add=True)
    taken_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["began", "id"]
        indexes = [
            models.Index(fields=["owner", "room", "began"], name="handover_of_room"),
            models.Index(fields=["created_at"], name="handover_age"),
        ]

    def __str__(self) -> str:
        return str(self.pk)
