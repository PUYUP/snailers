"""Washi of someone's own as an SVG, for the web: drawn as the app does it on a straight strip
(`paintPrint` and `_paintOwn` in the app's canvas/paint.dart). Change them together."""

import math
from collections.abc import Callable, Iterable, Mapping
from typing import Any

from django.utils.html import escape
from django.utils.safestring import mark_safe

from apps.feed.looks import LOOKS

WIDE = 15.0  # of a strip, in millimetres
EDGE = 2.25  # above and below it
PIECE = 4.0  # stickers put on by hand come again after so many widths
MOST = 400  # of anything on one strip

type Color = tuple[int, int, int]


def color_of(argb: Any) -> Color:
    value = int(argb)
    return (value >> 16 & 255, value >> 8 & 255, value & 255)


def _hex(color: Color) -> str:
    return "#{:02x}{:02x}{:02x}".format(*color)


def _between(one: Color, other: Color) -> Color:
    red, green, blue = ((a + b) // 2 for a, b in zip(one, other, strict=True))
    return (red, green, blue)


def _finite(value: Any, least: float, most: float) -> float:
    number = float(value)
    if not math.isfinite(number):
        raise ValueError("not a number")
    return min(max(number, least), most)


def washi(look: Mapping[str, Any], urls: Mapping[str, str], looks_at: str, long: float) -> str:
    """A strip `long` millimetres long. `urls`: the pictures of its maker by name; those that
    come with the app are at `looks_at`."""
    try:
        color = color_of(look["color"])
        inside = [*_print(look, color, long), *_stickers(look, urls, looks_at, long)]
    except KeyError, TypeError, ValueError:
        color, inside = color_of(look.get("color") or 0xFFF5B63F), []
    # Each strip has a clip of its own on the page: the name of its tear.
    tear = f"t{round(long)}"
    svg = (
        f'<svg viewBox="0 0 {long:g} {WIDE + EDGE * 2:g}" aria-hidden="true">'
        f'<g transform="translate(0 {EDGE:g})" clip-path="url(#{tear})">'
        f'<path fill="{_hex(color)}" fill-opacity=".93" d="M0 0H{long:g}V{WIDE:g}H0z"/>'
        f"{''.join(inside)}</g></svg>"
    )
    return mark_safe(svg)  # noqa: S308 (numbers, and addresses that are escaped)


def tear(long: float) -> str:
    """The outline of a strip of that length, torn at both ends."""
    teeth, bite = 5, 1.1
    steps = range(1, teeth * 2 + 1)
    right = [(long if one % 2 == 0 else long - bite, WIDE * one / (teeth * 2)) for one in steps]
    left = [(0.0 if one % 2 == 0 else bite, WIDE - WIDE * one / (teeth * 2)) for one in steps]
    points = "L".join(
        f"{x:.2f} {y:.2f}" for x, y in [(0.0, 0.0), (long, 0.0), *right, (0.0, WIDE), *left]
    )
    return f"M{points}z"


def _print(look: Mapping[str, Any], under: Color, long: float) -> Iterable[str]:
    given = look.get("print")
    if not isinstance(given, dict) or not given.get("colors"):
        return []
    colors = [color_of(one) for one in given["colors"][:8]]
    rows = int(_finite(given.get("rows", 3), 1, 8))
    cell = WIDE / rows
    paths: dict[Color, list[str]] = {}

    def of(index: int) -> Color:
        return colors[index % len(colors)]

    def polygon(color: Color, *points: tuple[float, float]) -> None:
        # In cells, from the left of the column at hand.
        line = "L".join(f"{(at + x) * cell:.2f} {y * cell:.2f}" for x, y in points)
        paths.setdefault(color, []).append(f"M{line}z")

    def box(color: Color, x: float, y: float, wide: float, high: float) -> None:
        right, under_it = x + wide + 0.02, y + high + 0.02
        polygon(color, (x, y), (right, y), (right, under_it), (x, under_it))

    def checks() -> None:
        for j in range(rows):
            if (at + j) % 2:
                box(of((at + j) // 2), 0, j, 1, 1)

    def gingham() -> None:
        for j in range(rows):
            down, across = of(at // 2), of(j // 2)
            if at % 2 == 0:
                box(_between(down, across if j % 2 == 0 else under), 0, j, 1, 1)
            elif j % 2 == 0:
                box(_between(under, across), 0, j, 1, 1)

    def grid() -> None:
        box(of(at), 0.44, 0, 0.12, rows)
        for j in range(rows):
            box(of(j), 0, j + 0.44, 1, 0.12)

    def stripes() -> None:
        if at % 2:
            box(of(at // 2), 0, 0, 1, rows)

    def lines() -> None:
        high = rows / (rows * 2 + 1)
        for j in range(rows):
            box(of(j), 0, (j * 2 + 1) * high, 1, high)

    def slanted() -> None:
        for j in range(rows):
            if (at + j) % 2:
                polygon(of((at + j) // 2), (0, j), (1, j), (0, j + 1))
            else:
                polygon(of((at + j + 1) // 2), (1, j), (1, j + 1), (0, j + 1))

    def dots() -> None:
        size = cell * 0.3
        for j in range(rows + at % 2):
            x, y = (at + 0.5) * cell, (j + (0 if at % 2 else 0.5)) * cell
            paths.setdefault(of(at // 2 + j), []).append(
                f"M{x - size:.2f} {y:.2f}a{size:.2f} {size:.2f} 0 1 0 {size * 2:.2f} 0"
                f"a{size:.2f} {size:.2f} 0 1 0 {-size * 2:.2f} 0z"
            )

    def triangles() -> None:
        for j in range(rows):
            polygon(of(at + j), (0.5, j + 0.1), (0.95, j + 0.9), (0.05, j + 0.9))

    weaves: dict[str, Callable[[], None]] = {
        "checks": checks,
        "gingham": gingham,
        "grid": grid,
        "stripes": stripes,
        "lines": lines,
        "slanted": slanted,
        "dots": dots,
        "triangles": triangles,
    }
    weave = weaves.get(str(given.get("weave")))
    if weave is None:
        return []
    for at in range(-1, math.ceil(long / cell) + 1):  # noqa: B007 (the weaves read it)
        weave()
    return [f'<path fill="{_hex(color)}" d="{"".join(d)}"/>' for color, d in paths.items()]


def _laid(look: Mapping[str, Any]) -> tuple[list[tuple[str, float, float, float, float]], float]:
    """(picture, along, across, size, turn) of each, in widths, and after how many they repeat."""
    if by_hand := look.get("spots"):
        return [
            (
                str(one["picture"]),
                _finite(one["x"], 0, PIECE),
                _finite(one["y"], -2, 2),
                _finite(one["size"], 0.2, 2),
                _finite(one.get("turn", 0), -7, 7),
            )
            for one in by_hand[:50]
        ], PIECE
    pictures = [str(one) for one in look["pictures"]]
    size, lay = _finite(look["size"], 0.05, 4), look.get("lay")
    step = size + _finite(look["gap"], 0, 10)
    count = len(pictures) * (2 if lay != "straight" and len(pictures) % 2 else 1)
    down = {"zigzag": 0.13}.get(str(lay), 0)
    turn = {"tilted": 0.26}.get(str(lay), 0)
    return [
        (
            pictures[i % len(pictures)],
            (i + 0.5) * step,
            down if i % 2 else -down,
            size,
            turn if i % 2 else -turn,
        )
        for i in range(count)
    ], count * step


def _stickers(
    look: Mapping[str, Any], urls: Mapping[str, str], looks_at: str, long: float
) -> Iterable[str]:
    spots, repeat = _laid(look)
    drawn: list[str] = []
    for picture, along, across, size, turn in spots:
        what = _picture(picture, size * WIDE, urls, looks_at)
        reach = size * WIDE * 0.75
        x = along * WIDE - repeat * WIDE
        while what and x < long + reach and len(drawn) < MOST:
            if x > -reach:
                drawn.append(
                    f'<g transform="translate({x:.2f} {(0.5 + across) * WIDE:.2f}) '
                    f'rotate({math.degrees(turn):.1f})">{what}</g>'
                )
            x += repeat * WIDE
    return drawn


def _picture(name: str, side: float, urls: Mapping[str, str], looks_at: str) -> str:
    parts = name.split("/")
    if len(parts) == 3 and parts[0] == "shape":
        outline = LOOKS["shapes"].get(parts[1])
        color = _hex(color_of(int(parts[2], 16)))
        return (
            f'<path fill="{color}" transform="scale({side:.2f})" d="{outline}"/>' if outline else ""
        )
    url = sticker_url(name, looks_at) if len(parts) == 2 else urls.get(name)
    if not url:
        return ""
    half = side / 2
    return (
        f'<image href="{escape(url)}" x="{-half:.2f}" y="{-half:.2f}" '
        f'width="{side:.2f}" height="{side:.2f}"/>'
    )


def sticker_url(name: str, looks_at: str) -> str | None:
    """Of a sticker that comes with the app."""
    if name not in LOOKS["names"]["sticker"]:
        return None
    return f"{looks_at}/sticker-{('any' + name if name[0] == '/' else name).replace('/', '-')}.png"
