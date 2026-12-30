"""The sound of someone at their journal (docs/sound.md)."""

from django.conf import settings
from django.db import models

from apps.journal.models import KEY_LENGTH

TITLE_LENGTH = 200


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


class Kind(models.TextChoices):
    LIVE = "live"  # `about` is the id of the live session
    PAGE = "page"  # `about` is the key of the page of a digital journal


class Share(models.Model):
    """What others hear of how something was made, as its maker chose. Without one they hear
    nothing. Whoever may open the creation may hear it."""

    class Heard(models.TextChoices):
        EXCERPTS = "excerpts"
        FULL = "full"

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    kind = models.CharField(max_length=10, choices=Kind)
    about = models.CharField(max_length=KEY_LENGTH)
    creation = models.ForeignKey("collection.Item", on_delete=models.CASCADE, related_name="sounds")
    heard = models.CharField(max_length=10, choices=Heard)
    # The excerpts, one behind the other in one file.
    file = models.FileField(blank=True)
    size = models.PositiveIntegerField(default=0)
    ms = models.PositiveIntegerField()
    parts = models.JSONField(
        default=list,
        blank=True,
        help_text="[{at, began, ms}]: where in the file, from when. In full: the ids of `Kept`.",
    )
    levels = models.BinaryField(default=b"", blank=True)  # of the file, twice a second
    changed_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-id"]
        constraints = [
            models.UniqueConstraint(fields=["owner", "kind", "about"], name="share_of_sound_once")
        ]

    def __str__(self) -> str:
        return f"{self.kind} {self.about}: {self.heard}"


class ShareUse(models.Model):
    """Something of which excerpts were shared, counted once however often they change. Stays
    when they're taken back."""

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    kind = models.CharField(max_length=10, choices=Kind)
    about = models.CharField(max_length=KEY_LENGTH)
    made_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["owner", "kind", "about"], name="share_use_once")
        ]
        indexes = [models.Index(fields=["owner", "made_at"], name="share_use_of_month")]

    def __str__(self) -> str:
        return f"{self.owner_id}: {self.made_at:%Y-%m-%d}"


class Kept(models.Model):
    """A stretch of someone's recording as it was, for them alone (`cloud`). What the phone
    knows as one recording can be several of these: a pause begins a new one."""

    id = models.UUIDField(primary_key=True)  # the phone that recorded it made it
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    kind = models.CharField(max_length=10, choices=Kind)
    about = models.CharField(max_length=KEY_LENGTH)
    title = models.CharField(max_length=TITLE_LENGTH, blank=True)
    began = models.BigIntegerField()  # milliseconds since 1970
    ms = models.PositiveIntegerField()
    levels = models.BinaryField()  # how loud it was, twice a second
    file = models.FileField()
    size = models.PositiveIntegerField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["began", "id"]
        verbose_name_plural = "kept"
        indexes = [models.Index(fields=["owner", "kind", "about", "began"], name="kept_of_what")]

    def __str__(self) -> str:
        return str(self.pk)
