import re
from pathlib import Path
from typing import Any

import yaml
from allauth.account import app_settings as account_settings
from allauth.headless import app_settings as headless_settings
from allauth.headless.spec.internal.schema import get_schema
from allauth.headless.tokens.strategies.jwt import JWTTokenStrategy
from django.core.management.base import BaseCommand, CommandParser


def _add_implicit_object_types(node: Any) -> None:
    """allauth omits `type: object` on some union branches; strict generators need it."""
    if isinstance(node, dict):
        if "properties" in node and "type" not in node and "$ref" not in node:
            node["type"] = "object"
        for value in node.values():
            _add_implicit_object_types(value)
    elif isinstance(node, list):
        for value in node:
            _add_implicit_object_types(value)


def _restrict_login_methods(schemas: dict[str, Any]) -> None:
    """
    allauth's static spec always offers username/email/phone login. Keep only the
    methods enabled in ACCOUNT_LOGIN_METHODS so clients get a precise request type.
    """
    enabled = set(account_settings.LOGIN_METHODS)
    login = schemas["Login"]
    for index, part in enumerate(login.get("allOf", [])):
        if "anyOf" not in part:
            continue
        branches = [b for b in part["anyOf"] if set(b.get("required", [])) & enabled]
        login["allOf"][index] = branches[0] if len(branches) == 1 else {"anyOf": branches}


_UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
_STABLE_UUID = "019a0000-0000-7000-8000-000000000000"


def _stabilise_examples(node: Any) -> Any:
    """
    allauth renders random UUIDs into examples on every call; pin them so the exported
    file is byte-for-byte reproducible (required for the CI drift check).
    """
    if isinstance(node, dict):
        return {key: _stabilise_examples(value) for key, value in node.items()}
    if isinstance(node, list):
        return [_stabilise_examples(value) for value in node]
    if isinstance(node, str) and _UUID_RE.match(node):
        return _STABLE_UUID
    return node


def _declare_jwt_refresh_token(schemas: dict[str, Any]) -> None:
    """The JWT strategy returns `meta.refresh_token` on login, but allauth's spec omits it."""
    if not isinstance(headless_settings.TOKEN_STRATEGY, JWTTokenStrategy):
        return
    schemas["BaseAuthenticationMeta"]["properties"]["refresh_token"] = {
        "type": "string",
        "description": "The refresh token (`app` clients with the JWT token strategy only).",
    }


def _add_operation_ids(spec: dict[str, Any]) -> None:
    """Short, stable operation ids (e.g. `post_auth_login`) -> readable client method names."""
    for path, item in spec["paths"].items():
        route = path.split("/v1/", 1)[-1]
        slug = route.replace("/", "_").replace("-", "_").strip("_")
        for method, operation in item.items():
            if isinstance(operation, dict) and "responses" in operation:
                operation.setdefault("operationId", f"{method}_{slug}")


class Command(BaseCommand):
    help = (
        "Export the django-allauth headless OpenAPI spec, specialised for the current "
        "settings (enabled clients/flows/signup fields), so mobile clients can be generated."
    )

    def add_arguments(self, parser: CommandParser) -> None:
        parser.add_argument("--file", required=True, help="Output path (.yaml)")

    def handle(self, *args: object, **options: str) -> None:
        spec = get_schema()
        spec["servers"] = [{"url": "/"}]
        schemas = spec["components"]["schemas"]
        _restrict_login_methods(schemas)
        _declare_jwt_refresh_token(schemas)
        _add_implicit_object_types(spec)
        _add_operation_ids(spec)
        spec = _stabilise_examples(spec)

        path = Path(options["file"])
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(yaml.safe_dump(spec, sort_keys=False, allow_unicode=True))
        self.stdout.write(self.style.SUCCESS(f"Wrote {path}"))
