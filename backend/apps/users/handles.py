"""Which handles nobody can take: the words of the app's own addresses, and whatever others
could take for snailog itself.

Someone called @snailog.official or @snai1og could ask for a password or for money, and be
believed. So a name is read as a person would at a glance: without dots and underscores, with
a 1 for an l or an i, and with a letter wrong, missing or too many.
"""

import re

RESERVED_HANDLES = frozenset(
    {
        "about",
        "account",
        "admin",
        "administrator",
        "api",
        "blocked",
        "feed",
        "help",
        "live",
        "logi",  # the snail itself
        "me",
        "moderator",
        "official",
        "privacy",
        "public",
        "security",
        "settings",
        "staff",
        "suggested",
        "support",
        "system",
        "team",
        "terms",
    }
)

# Not to be in a name at all; whoever uses the app is a snailoger.
_BRANDS = ("snailog", "snailstamp")
# Not to be nearly the name either.
_NEARLY = ("snailog", "snailoger", "snailstamp")
# What makes a name sound as if it's from the app, around something that's nearly the brand;
# read with each letter once.
_AROUND = re.compile(
    r"^(?:the|real|my|akun|admin|team|tim|oficial|resmi)+"
    r"|(?:oficial|resmi|admin|suport|help|bantuan|team|tim|care|cs|aps?|id|hq|pro|journal"
    r"|jurnal|com)+$"
)
_DIGITS: dict[str, str | int | None] = {
    "0": "o",
    "3": "e",
    "4": "a",
    "5": "s",
    "6": "g",
    "7": "t",
    "8": "b",
    "9": "g",
}


def is_reserved(handle: str) -> bool:
    """`handle` in lowercase."""
    return handle in RESERVED_HANDLES or _is_like_the_brand(handle)


def _is_like_the_brand(handle: str) -> bool:
    for one in "li":  # a 1 can be either
        read = handle.translate(str.maketrans({**_DIGITS, "1": one}))
        # Digits behind a name say nothing: @snalog88.
        bare = handle.rstrip("0123456789").translate(str.maketrans({**_DIGITS, "1": one}))
        whole = _once(re.sub(r"[_.]", "", read))
        if any(brand in whole for brand in _BRANDS):
            return True
        parts = [part for name in (read, bare) for part in re.split(r"[_.]+", name)]
        for part in {whole, _once(re.sub(r"[_.]", "", bare)), *map(_once, parts)}:
            if any(_nearly(name, brand) for name in (part, _core(part)) for brand in _NEARLY):
                return True
    return False


def _once(name: str) -> str:
    """Letters that are there twice in a row, once: @snaillog."""
    return re.sub(r"(.)\1+", r"\1", name)


def _core(name: str) -> str:
    return _AROUND.sub("", name)


def _nearly(name: str, brand: str) -> bool:
    """The same but for one letter: another one, one too many or too few, or two swapped.
    Someone who loves snails means no harm."""
    if name.startswith(("snailov", "snailover")):
        return False
    if name == brand:
        return True
    if abs(len(name) - len(brand)) > 1:
        return False
    at = next(
        (i for i, (a, b) in enumerate(zip(name, brand, strict=False)) if a != b),
        min(len(name), len(brand)),
    )
    return (
        name[at + 1 :] == brand[at + 1 :]
        or name[at + 1 :] == brand[at:]
        or name[at:] == brand[at + 1 :]
        or (name[at : at + 2] == brand[at : at + 2][::-1] and name[at + 2 :] == brand[at + 2 :])
    )
