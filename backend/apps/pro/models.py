from django.conf import settings
from django.db import models


class Membership(models.Model):
    """Someone's snailog PRO, up to a moment. Kept once it has run out."""

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, primary_key=True, related_name="pro"
    )
    until = models.DateTimeField()

    def __str__(self) -> str:
        return f"{self.user} until {self.until:%Y-%m-%d}"
