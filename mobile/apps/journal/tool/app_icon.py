"""Draws the app's icons: the snail of `snailog_core/lib/src/ui/snail.dart` on butter paper.

Run from anywhere with Pillow at hand: `backend/.venv/bin/python mobile/apps/journal/tool/app_icon.py`
"""

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

APP = Path(__file__).resolve().parent.parent
PAPER, DOT = "#FFD97F", "#F3C457"
INK, SKIN, SHELL, SWIRL = "#2B211B", "#F6C98B", "#F58A1F", "#FFE9CF"
BIG = 2048


def bezier(start, *curves):
    """Points along relative cubic curves (and lines, given as one point)."""
    x, y = start
    points = [start]
    for curve in curves:
        if len(curve) == 2:
            x, y = x + curve[0], y + curve[1]
            points.append((x, y))
            continue
        (ax, ay, bx, by, cx, cy) = curve
        for i in range(1, 33):
            t = i / 32
            u = 1 - t
            points.append(
                (
                    x + 3 * u * u * t * ax + 3 * u * t * t * bx + t**3 * cx,
                    y + 3 * u * u * t * ay + 3 * u * t * t * by + t**3 * cy,
                )
            )
        x, y = x + cx, y + cy
    return points


def snail(width, colour=True):
    """The snail, `width` pixels wide, on nothing. One colour: a silhouette with its lines cut out."""
    s = width / 62  # its lines and feelers reach past the 58 it is drawn in
    image = Image.new("RGBA", (round(62 * s), round(44 * s)))
    draw = ImageDraw.Draw(image)

    def at(points):
        return [((x + 1.5) * s, y * s) for x, y in points]

    def stroke(points, fill, weight):
        r = weight * s / 2
        pts = at(points)
        draw.line(pts, fill=fill, width=round(weight * s), joint="curve")
        for x, y in pts:
            draw.ellipse((x - r, y - r, x + r, y + r), fill=fill)

    def disc(x, y, r, fill):
        x += 1.5
        draw.ellipse(((x - r) * s, (y - r) * s, (x + r) * s, (y + r) * s), fill=fill)

    ink = INK if colour else "#FFFFFF"
    cut = (0, 0, 0, 0)
    body = bezier(
        (3, 41), (8, -1, 8, -7, 16, -7), (18, 0), (5, 0, 6, -5, 6, -11), (0, -5, 10, -6, 11, 1), (1, 9, -4, 17, -13, 17)
    )
    draw.polygon(at(body), fill=SKIN if colour else ink)
    stroke([*body, body[0]], ink, 2.6)
    for a, b in (((45, 18), (43, 9)), ((52, 18), (55, 9))):
        stroke([a, b], ink, 2.6)
    disc(43, 7, 3.4, ink)
    disc(55, 7, 3.4, ink)
    stroke(bezier((47, 27), (1, 2, 4, 2, 5, 0)), INK if colour else cut, 2)
    if not colour:
        disc(25, 21, 17.6, cut)
    disc(25, 21, 16.2, ink)
    if colour:
        disc(25, 21, 13.7, SHELL)
    swirl = []
    for step in range(181):
        t = step / 180
        angle = 0.4 + t * 3.4 * math.pi
        swirl.append((25 + math.cos(angle) * 9.5 * t, 21.5 + math.sin(angle) * 9.5 * t))
    stroke(swirl, SWIRL if colour else cut, 2.8)
    return image


def paper(size=BIG):
    image = Image.new("RGBA", (size, size), PAPER)
    draw = ImageDraw.Draw(image)
    step, r = size / 9, size / 130
    for row in range(9):
        for column in range(9):
            x, y = (column + 0.5) * step, (row + 0.5) * step
            draw.ellipse((x - r, y - r, x + r, y + r), fill=DOT)
    return image


def placed(base, drawing):
    base.alpha_composite(
        drawing, ((base.width - drawing.width) // 2, (base.height - drawing.height) // 2)
    )
    return base


def save(image, path, size, opaque=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    small = image.resize((size, size), Image.Resampling.LANCZOS)
    (small.convert("RGB") if opaque else small).save(path, optimize=True)


def rounded(image, radius):
    mask = Image.new("L", image.size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *image.size), image.width * radius, fill=255)
    out = Image.new("RGBA", image.size)
    out.paste(image, mask=mask)
    return out


full = placed(paper(), snail(BIG * 0.66))
safe = placed(paper(), snail(BIG * 0.52))  # masked to a circle by the launcher
clear = Image.new("RGBA", (BIG, BIG))

ios = APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for icon in json.loads((ios / "Contents.json").read_text())["images"]:
    if name := icon.get("filename"):
        points, scale = float(icon["size"].split("x")[0]), int(icon["scale"][0])
        save(full, ios / name, round(points * scale), opaque=True)

res = APP / "android/app/src/main/res"
for density, scale in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)):
    folder = res / f"mipmap-{density}"
    save(rounded(full, 0.22), folder / "ic_launcher.png", round(48 * scale))
    # Adaptive: 108 dp, of which the middle 66 always shows.
    save(paper(), folder / "ic_launcher_background.png", round(108 * scale), opaque=True)
    save(placed(clear.copy(), snail(BIG * 0.5)), folder / "ic_launcher_foreground.png", round(108 * scale))
    save(
        placed(clear.copy(), snail(BIG * 0.5, colour=False)),
        folder / "ic_launcher_monochrome.png",
        round(108 * scale),
    )
(res / "mipmap-anydpi-v26").mkdir(exist_ok=True)
(res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
    """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
"""
)

web = APP / "web"
save(rounded(full, 0.22), web / "favicon.png", 48)
for size in (192, 512):
    save(rounded(full, 0.22), web / f"icons/Icon-{size}.png", size)
    save(safe, web / f"icons/Icon-maskable-{size}.png", size, opaque=True)
