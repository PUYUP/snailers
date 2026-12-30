"""Videos people recorded of their journaling, kept for them (docs/video.md)."""

from django.conf import settings
from django.db import models

TITLE_LENGTH = 200


class KeptVideo(models.Model):
    """A piece of someone's video as it was, for them alone (`cloud`). What they know as one video
    is all pieces of the same `take`: the phone begins a new one every few minutes."""

    id = models.UUIDField(primary_key=True)  # the phone that recorded it made it
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    session = models.UUIDField(help_text="The live session, which may be gone by now.")
    take = models.UUIDField(help_text="Also the id of its moment in the session.")
    title = models.CharField(max_length=TITLE_LENGTH, blank=True)
    began = models.BigIntegerField()  # milliseconds since 1970
    ms = models.PositiveIntegerField()
    heard = models.BooleanField(help_text="It has its own sound.")
    file = models.FileField()
    size = models.PositiveIntegerField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["began", "id"]
        indexes = [
            models.Index(fields=["owner", "take", "began"], name="kept_video_of_take"),
            models.Index(fields=["owner", "id"], name="kept_video_of_owner"),
        ]

    def __str__(self) -> str:
        return str(self.pk)
