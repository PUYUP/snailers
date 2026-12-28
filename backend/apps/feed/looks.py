"""How the app draws and calls its own things, for the pages on the web. The app writes
`looks.json` itself, and the pictures that go with it into site/static/looks/: `make web-looks`."""

import json
from pathlib import Path
from typing import Any

from django.utils import translation

LOOKS: dict[str, Any] = json.loads(Path(__file__).with_name("looks.json").read_text("utf-8"))
OWN = "Handmade"
WITH_COMMA = {"id", "de", "fr", "es", "pt-br", "it", "pl"}


def in_language(word: str) -> str:
    """A name from the app, or a unit, in the language of whoever looks."""
    return str(LOOKS["words"].get(translation.get_language() or "", {}).get(word, word))


def used_name(kind: str, key: str) -> str:
    """What something on a page is called, as `usedName` does in the app."""
    return in_language(_used_name(kind, key))


def _used_name(kind: str, key: str) -> str:
    names: dict[str, dict[str, str]] = LOOKS["names"]
    match kind:
        case "photo":
            return "Photo"
        case "stamp" if key in ("bar", "round"):
            return "Date"
        case "stamp":
            return names["sticker"].get(key, OWN)
        case "font":
            return "Plus Jakarta Sans" if key == "PlusJakartaSans" else key
        case "pen":
            return names["pen"].get(key, key)
        case "paper":
            return names["paper"].get(key.rsplit("/", 1)[-1], OWN)
        case _:
            return names.get(kind, {}).get(key, OWN)


def used_amount(kind: str, amount: float | None) -> str:
    if amount is None:
        return ""
    if kind != "washi":
        return f"{round(amount)}×"  # noqa: RUF001 (as the app writes it)
    length = f"{amount / 10:.1f} cm" if amount < 1000 else f"{amount / 1000:.2f} m"
    return length.replace(".", ",") if translation.get_language() in WITH_COMMA else length
