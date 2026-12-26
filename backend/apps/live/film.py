"""Draws the short video of a live session: its photos land one by one on a growing pile
of prints while the snail crawls along the timeline, and it ends on the finished work.

Knows nothing of the database: `render` takes a `Story` and answers an MP4 (H.264, no
sound: people add their own music where they post it).

What matters stays clear of the top, the bottom and the right edge, where Instagram and
TikTok put their own buttons.
"""

import io
import math
import random
import tempfile
from collections.abc import Callable, Iterator
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

import av
from av.video.reformatter import ColorRange, Colorspace
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

ASSETS = Path(__file__).resolve().parent / "assets"
WIDTH, HEIGHT, FPS = 1080, 1920, 30
OPENING, ENDING, TOTAL = 1.8, 3.2, 15.0  # seconds
MOST_SHOTS = 8
SHORTEST_SHOT, LONGEST_SHOT = 1.2, 2.2

PAPER, DOT, INK, FADED = "#F6EEE2", "#E3D7C5", "#2B211B", "#6A5F56"
ORANGE, WHITE = "#F58A1F", "#FFFFFF"
TAPES = ("#F2937E", "#8E7BD8", "#F5B63F", "#6FAFB8", "#8FAE6B")
BUTTER = "#FFD97F"

PILE = (540, 790)  # the middle of the pile of prints
LINE_Y, LINE = 1600, (130, 900)


@dataclass(frozen=True)
class Shot:
    photo: bytes
    minutes: int  # since the start
    note: str = ""


@dataclass(frozen=True)
class Story:
    name: str
    maker: str
    facts: tuple[str, ...]  # "1 h 40 m", "5 materials"…
    shots: tuple[Shot, ...]
    finished: bytes
    logo: bool = True


def pick[T](items: list[T], most: int = MOST_SHOTS) -> list[T]:
    """Spread evenly over all of them, the first and the last included."""
    if len(items) <= most:
        return items
    return [items[round(i * (len(items) - 1) / (most - 1))] for i in range(most)]


def elapsed(minutes: int) -> str:
    hours, rest = divmod(minutes, 60)
    if not hours:
        return f"{rest} m"
    return f"{hours} h {rest} m" if rest else f"{hours} h"


# ------------------------------------------------------------------------------- words


@lru_cache(maxsize=32)
def _font(file: str, size: int, weight: int) -> ImageFont.FreeTypeFont:
    font = ImageFont.truetype(ASSETS / file, size)
    font.set_variation_by_axes([weight])
    return font


def _hand(size: int) -> ImageFont.FreeTypeFont:
    return _font("Caveat.ttf", size, 700)


def _sans(size: int, weight: int = 700) -> ImageFont.FreeTypeFont:
    return _font("PlusJakartaSans.ttf", size, weight)


@lru_cache(maxsize=2048)
def _has(char: str) -> bool:
    font = _hand(40)
    return char == " " or bytes(font.getmask(char)) != bytes(font.getmask("\U0010ffff"))


def writable(text: str) -> str:
    """Without what the fonts can't write (emoji, other scripts), which would be boxes."""
    return " ".join("".join(c if _has(c) else " " for c in " ".join(text.split())).split())


def _lines(text: str, font: ImageFont.FreeTypeFont, width: float, most: int) -> list[str]:
    lines: list[str] = []
    line = ""
    for word in text.split():
        longer = f"{line} {word}".strip()
        if font.getlength(longer) <= width:
            line = longer
            continue
        if line:
            lines.append(line)
        while font.getlength(word) > width:  # one endless word
            cut = next(i for i in range(len(word), 0, -1) if font.getlength(word[:i]) <= width)
            lines.append(word[:cut])
            word = word[cut:]
        line = word
    if line:
        lines.append(line)
    if len(lines) > most:
        last = lines[most - 1]
        while last and font.getlength(f"{last}…") > width:
            last = last[:-1]
        lines = [*lines[: most - 1], f"{last.rstrip()}…"]
    return lines


def _write(
    image: Image.Image,
    text: str,
    y: float,
    font: ImageFont.FreeTypeFont,
    *,
    fill: str = INK,
    middle: float = WIDTH / 2,
    width: float = 840,
    most: int = 2,
    leading: float = 1.05,
) -> float:
    """Centred lines from `y` down; answers where they end."""
    draw = ImageDraw.Draw(image)
    for line in _lines(text, font, width, most):
        draw.text((middle, y), line, fill=fill, font=font, anchor="ma")
        y += font.size * leading
    return y


# ------------------------------------------------------------------------------- paper


def _page() -> Image.Image:
    image = Image.new("RGB", (WIDTH, HEIGHT), PAPER)
    draw = ImageDraw.Draw(image)
    for x in range(30, WIDTH, 60):
        for y in range(30, HEIGHT, 60):
            draw.ellipse((x - 3, y - 3, x + 3, y + 3), fill=DOT)
    return image


def _tape(width: int, color: str) -> Image.Image:
    """Washi tape: striped, a little see-through, torn at both ends."""
    height = 58
    tape = Image.new("RGBA", (width, height), color)
    stripes = ImageDraw.Draw(tape)
    for x in range(-height, width, 34):
        stripes.line((x, height, x + height, 0), fill="#FFFFFF", width=9)
    tape = Image.blend(Image.new("RGBA", tape.size, color), tape, 0.45)
    shape = Image.new("L", tape.size, 0)
    teeth = 6
    step = height / teeth
    left = [(9 if i % 2 else 0, i * step) for i in range(teeth + 1)]
    right = [(width - 1 - x, y) for x, y in reversed(left)]
    ImageDraw.Draw(shape).polygon([*left, *right], fill=226)
    tape.putalpha(shape)
    return tape


def _print(photo: bytes, box: tuple[int, int], tape: str, tilt: float) -> Image.Image:
    """A photo print with a white edge, a shadow and a strip of tape."""
    with Image.open(io.BytesIO(photo)) as opened:
        opened.draft("RGB", box)
        picture = ImageOps.contain(opened.convert("RGB"), box, Image.Resampling.LANCZOS)
    edge, around = 22, 70
    w, h = picture.width + edge * 2, picture.height + edge * 2
    size = (w + around * 2, h + around * 2)
    shadow = Image.new("L", size, 0)
    ImageDraw.Draw(shadow).rectangle((around, around + 14, around + w, around + h + 14), fill=70)
    card = Image.new("RGBA", size, "#4A3420")
    card.putalpha(shadow.filter(ImageFilter.GaussianBlur(16)))
    card.paste(WHITE, (around, around, around + w, around + h))
    card.paste(picture, (around + edge, around + edge))
    strip = _tape(min(300, w // 2), tape).rotate(-tilt * 2.2, Image.Resampling.BICUBIC, expand=True)
    card.alpha_composite(strip, ((size[0] - strip.width) // 2, around - strip.height // 2))
    return card


def _lay(
    page: Image.Image,
    card: Image.Image,
    at: tuple[float, float],
    *,
    scale: float = 1,
    tilt: float = 0,
    alpha: float = 1,
) -> None:
    """`card` around the point `at`. Drawn in one go at any size and angle, so slow
    movements glide instead of jumping from pixel to pixel."""
    angle = math.radians(tilt)
    cos, sin = math.cos(angle) / scale, math.sin(angle) / scale
    half_w = (abs(card.width * cos) + abs(card.height * sin)) * scale**2 / 2
    half_h = (abs(card.width * sin) + abs(card.height * cos)) * scale**2 / 2
    left, top = max(0, math.floor(at[0] - half_w)), max(0, math.floor(at[1] - half_h))
    right = min(page.width, math.ceil(at[0] + half_w))
    bottom = min(page.height, math.ceil(at[1] + half_h))
    if right <= left or bottom <= top:
        return
    x, y = left - at[0], top - at[1]
    laid = card.transform(
        (right - left, bottom - top),
        Image.Transform.AFFINE,
        (
            cos,
            -sin,
            cos * x - sin * y + card.width / 2,
            sin,
            cos,
            sin * x + cos * y + card.height / 2,
        ),
        Image.Resampling.BILINEAR,
    )
    mask = laid.getchannel("A")
    if alpha < 1:
        mask = mask.point([round(v * alpha) for v in range(256)])
    page.paste(laid, (left, top), mask)


# ---------------------------------------------------------------------------- movement


def _ease(t: float) -> float:
    t = min(1.0, max(0.0, t))
    return 1 - (1 - t) ** 3


def _bounce(t: float) -> float:
    """From 0 to 1, a little past it, and back."""
    t = min(1.0, max(0.0, t)) - 1
    return 1 + 2.7 * t**3 + 1.7 * t**2


class _Film:
    def __init__(self, story: Story) -> None:
        self.story = story
        self.page = _page()
        with Image.open(ASSETS / "snail.png") as snail:
            self.snail = snail.convert("RGBA")
        shots = len(story.shots)
        self.each = min(LONGEST_SHOT, max(SHORTEST_SHOT, (TOTAL - OPENING - ENDING) / shots))
        self.length = shots * self.each
        # The same session always gives the same video.
        self.luck = random.Random(story.name)  # noqa: S311
        self.name = writable(story.name) or "Made live"

    def frames(self) -> Iterator[Image.Image]:
        yield from self._opening()
        yield from self._pile()
        yield from self._ending()

    def _for(self, seconds: float, draw: Callable[[float], Image.Image]) -> Iterator[Image.Image]:
        for frame in range(round(seconds * FPS)):
            yield draw(frame / FPS)

    def _opening(self) -> Iterator[Image.Image]:
        font = _hand(150 if len(self.name) < 26 else 116)
        rows = len(_lines(self.name, font, 760, 3))
        height = round(rows * font.size + 250)
        card = Image.new("RGBA", (980, height + 140), (0, 0, 0, 0))
        shadow = Image.new("L", card.size, 0)
        ImageDraw.Draw(shadow).rectangle((60, 84, 920, height + 84), fill=70)
        card.paste("#4A3420", (0, 0), shadow.filter(ImageFilter.GaussianBlur(16)))
        card.paste(WHITE, (60, 70, 920, height + 70))
        tape = _tape(320, TAPES[0]).rotate(3, Image.Resampling.BICUBIC, expand=True)
        card.alpha_composite(tape, ((980 - tape.width) // 2, 70 - tape.height // 2))
        end = _write(card, self.name, 130, font, middle=490, width=760, most=3)
        _write(card, writable(self.story.maker), end + 24, _sans(38), fill=FADED, middle=490)

        def draw(t: float) -> Image.Image:
            page = self.page.copy()
            grown = _bounce(t / 0.45)
            _lay(page, card, (540, 830), scale=0.7 + 0.3 * grown, tilt=-2, alpha=_ease(t / 0.2))
            x = -200 + 740 * _ease((t - 0.2) / 1.1)
            _lay(page, self.snail, (x, 830 + height / 2 + 150), tilt=2 * math.sin(t * 9))
            return page

        return self._for(OPENING, draw)

    def _line(self, page: Image.Image, now: float) -> None:
        """The timeline, a dot for every photo and the snail at `now` (0 to 1)."""
        draw = ImageDraw.Draw(page)
        left, right = LINE
        here = left + (right - left) * now
        for x in range(left, right, 26):
            draw.line((x, LINE_Y, min(x + 13, right), LINE_Y), fill="#CDBFAC", width=6)
        draw.line((left, LINE_Y, here, LINE_Y), fill=ORANGE, width=8)
        count = len(self.story.shots)
        for i in range(count):
            at = (i + 0.5) / count
            dot, r = left + (right - left) * at, 13
            done = now >= at
            draw.ellipse(
                (dot - r, LINE_Y - r, dot + r, LINE_Y + r),
                fill=ORANGE if done else PAPER,
                outline=ORANGE if done else "#CDBFAC",
                width=5,
            )
        _lay(page, self.snail, (here, LINE_Y - 58), scale=0.5, tilt=2.5 * math.sin(now * 90))

    def _pile(self) -> Iterator[Image.Image]:
        """Each print lands on those before it, which stay where they are."""
        pile = self.page.copy()
        _write(pile, self.name, 180, _hand(74), most=1)
        for index, shot in enumerate(self.story.shots):
            tilt = self.luck.uniform(1.5, 5) * (-1 if index % 2 else 1)
            at = (PILE[0] + self.luck.uniform(-26, 26), PILE[1] + self.luck.uniform(-20, 20))
            card = _print(shot.photo, (800, 850), TAPES[index % len(TAPES)], tilt)
            words = Image.new("RGBA", (WIDTH, 230), (0, 0, 0, 0))
            note = writable(shot.note)
            when = elapsed(shot.minutes) if shot.minutes else "Start"
            _write(words, when, 0, _sans(34, 800), fill="#84492A")
            _write(words, note, 48, _hand(66), width=860, most=1 if len(note) < 34 else 2)

            def draw(
                t: float,
                pile: Image.Image = pile,
                card: Image.Image = card,
                words: Image.Image = words,
                at: tuple[float, float] = at,
                tilt: float = tilt,
                index: int = index,
            ) -> Image.Image:
                page = pile.copy()
                landed = _bounce(t / 0.4)
                _lay(
                    page,
                    card,
                    (at[0], at[1] + 90 * (1 - _ease(t / 0.3))),
                    scale=1.22 - 0.22 * landed + 0.015 * t / self.each,
                    tilt=tilt + 5 * (1 - _ease(t / 0.4)),
                    alpha=_ease(t / 0.18),
                )
                self._words(page, words, _ease((t - 0.1) / 0.25))
                self._line(page, (index + t / self.each) / len(self.story.shots))
                return page

            yield from self._for(self.each, draw)
            _lay(pile, card, at, scale=1.015, tilt=tilt)

    @staticmethod
    def _words(page: Image.Image, words: Image.Image, alpha: float) -> None:
        # Over the paper, never over the prints: they end above it.
        mask = words.getchannel("A").point([round(v * alpha) for v in range(256)])
        page.paste(words, (0, 1300), mask)

    def _ending(self) -> Iterator[Image.Image]:
        story = self.story
        base = self.page.copy()
        end = _write(base, self.name, 1370, _hand(104), most=2, leading=0.92)
        facts = "  ·  ".join(story.facts)
        end = _write(base, facts, end + 26, _sans(36), fill=FADED, width=900)
        _write(base, writable(story.maker), end + 12, _sans(36, 800), fill="#84492A")
        card = _print(story.finished, (820, 920), TAPES[1], -2)
        sign = Image.new("RGBA", (420, 130), (0, 0, 0, 0))
        small = self.snail.resize((124, 88), Image.Resampling.LANCZOS)
        sign.alpha_composite(small, (20, 20))
        ImageDraw.Draw(sign).text((160, 64), "snailog", fill=INK, font=_sans(56, 800), anchor="lm")
        bits = [
            (
                self.luck.uniform(0, WIDTH),
                self.luck.uniform(-900, -40),
                self.luck.uniform(420, 760),
                self.luck.uniform(-300, 300),
                self.luck.choice((*TAPES, BUTTER)),
            )
            for _ in range(46)
        ]

        def draw(t: float) -> Image.Image:
            page = base.copy()
            _lay(
                page,
                card,
                (540, 790),
                scale=1.3 - 0.3 * _bounce(t / 0.5) + 0.02 * t / ENDING,
                tilt=-2 - 6 * (1 - _ease(t / 0.5)),
                alpha=_ease(t / 0.2),
            )
            if story.logo:
                _lay(page, sign, (540, 235), alpha=_ease((t - 0.4) / 0.4))
            pen = ImageDraw.Draw(page)
            for x, y, speed, spin, color in bits:  # confetti, over it all
                fallen = y + speed * t * 1.5
                a = math.radians(spin * t)
                dx, dy = math.cos(a) * 15, math.sin(a) * 15
                pen.line((x - dx, fallen - dy, x + dx, fallen + dy), fill=color, width=13)
            return page

        return self._for(ENDING, draw)


def render(story: Story) -> bytes:
    # A real file: starting to play before it is all there takes a second pass over it.
    with tempfile.NamedTemporaryFile(suffix=".mp4") as out:
        _encode(story, out.name)
        return Path(out.name).read_bytes()


def _encode(story: Story, path: str) -> None:
    with av.open(path, "w", format="mp4", options={"movflags": "faststart"}) as file:
        stream = file.add_stream(
            "libx264", rate=FPS, options={"preset": "veryfast", "crf": "21", "threads": "2"}
        )
        # HD colours, said out loud: players otherwise guess, and the paper changes tint.
        context = stream.codec_context
        context.width, context.height, context.pix_fmt = WIDTH, HEIGHT, "yuv420p"
        context.colorspace = context.color_primaries = context.color_trc = 1  # BT.709
        for image in _Film(story).frames():
            frame = av.VideoFrame.from_image(image).reformat(
                format="yuv420p",
                dst_colorspace=Colorspace.ITU709,
                dst_color_range=ColorRange.MPEG,
            )
            file.mux(stream.encode(frame))
        file.mux(stream.encode(None))
