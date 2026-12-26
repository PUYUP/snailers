"""Which app is calling. Each hobby ships as its own app (snailog journal, snailog catch,
snailog bonsai, ...) on this one backend, and says which in the `X-Snailog-App` header
(its module's slug). Accounts are shared: one sign-in works in every app."""

from rest_framework.request import Request

from apps.modules.registry import DEFAULT, Module

HEADER = "X-Snailog-App"


def client_app(request: Request) -> str | None:
    """The calling app's module, or None (an unknown value, or a client that didn't say)."""
    value = request.headers.get(HEADER, "").strip().lower()
    return value if value in Module.values else None


def hobby_of(request: Request | None) -> str:
    """The calling app's module; journaling for a client that didn't say."""
    return (client_app(request) if request else None) or DEFAULT.value
