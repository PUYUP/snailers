"""Per-user module settings. Every module shows on home unless the user hides it."""

from django.conf import settings
from django.db import models

from apps.modules.registry import Module


class HiddenModule(models.Model):
    """A module the user took off their home screen. Its data stays as it was."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="hidden_modules"
    )
    module = models.CharField(max_length=32, choices=Module.choices)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["user", "module"], name="modules_hidden_once"),
        ]

    def __str__(self) -> str:
        return f"{self.user_id} hides {self.module}"
