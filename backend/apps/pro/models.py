from django.conf import settings
from django.db import models


class Membership(models.Model):
    """Someone's snailog PRO, up to a moment. Kept once it has run out."""

    class Plan(models.TextChoices):
        MONTHLY = "monthly"
        YEARLY = "yearly"

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, primary_key=True, related_name="pro"
    )
    until = models.DateTimeField()
    # What the store says (`apps.pro.store`). No store: given by us, in the admin.
    store = models.CharField(max_length=40, blank=True)
    plan = models.CharField(max_length=10, choices=Plan, blank=True)
    renews = models.BooleanField(default=False)
    trial = models.BooleanField(default=False)
    # PRO + Recording: whole recordings are kept in the cloud. Empty: PRO alone.
    sound_until = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f"{self.user} until {self.until:%Y-%m-%d}"
