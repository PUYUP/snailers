"""Hashtags: one way to write each."""


def normalize_tag(name: str) -> str:
    """Hashtags are stored lowercase and without the leading '#'."""
    return name.strip().lstrip("#").strip().lower()
