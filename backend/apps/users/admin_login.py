"""Signing in to the admin. The app's own sign-in is watched over by allauth; this one isn't."""

import hashlib
from typing import Any

from allauth.account.adapter import get_adapter
from django.contrib.admin.forms import AdminAuthenticationForm
from django.core.cache import cache
from django.core.exceptions import ValidationError
from django.utils.translation import gettext as _

WAIT = 15 * 60  # seconds
FROM_ONE_PLACE, FOR_ONE_ACCOUNT = 10, 20  # wrong passwords, in that time


class CarefulLoginForm(AdminAuthenticationForm):
    """Passwords can't be guessed one after the other: after a few wrong ones it has to wait.
    Counted before looking, so many at the same moment don't get past it."""

    def clean(self) -> dict[str, Any]:
        email = str(self.cleaned_data.get("username") or "").strip().lower()
        place = get_adapter().get_client_ip(self.request) if self.request else ""
        tries = {_key("place", place): FROM_ONE_PLACE, _key("account", email): FOR_ONE_ACCOUNT}
        if any([_count(key) > most for key, most in tries.items()]):  # noqa: C419  # each counts
            raise ValidationError(_("Too many attempts. Try again later."), code="too_many")
        cleaned = super().clean()  # raises when it's wrong
        cache.delete_many(tries)
        return cleaned


def _key(of: str, who: str) -> str:
    return f"admin-login:{of}:{hashlib.sha256(who.encode()).hexdigest()[:32]}"


def _count(key: str) -> int:
    cache.add(key, 0, WAIT)
    try:
        return cache.incr(key)
    except ValueError:  # it ran out just now
        return 1
