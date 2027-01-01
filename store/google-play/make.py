"""The pictures of the Google Play listing, from the screens in `screens/`.

    backend/.venv/bin/python store/google-play/make.py

Needs Google Chrome. New screens: the app at 393x852 (tablet-…: 800x1280), any scale of 2 or
more, as WebP. Home, the live page, the digital journal and
the planner come from `mobile/packages/snailog_core/tool/site_shots.dart`.
"""

import subprocess
import tempfile
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SNAIL = (ROOT / "site/templates/snail.svg").read_text()

STRIPES = "repeating-linear-gradient(115deg,#f2937e 0 26px,#f7b5a5 26px 52px)"
DOTS = "radial-gradient(#fff 8px,#0000 9px) 0 0/42px 42px {}"
GINGHAM = "repeating-linear-gradient(90deg,#8fae6b 0 22px,#b4cb98 22px 44px)"
SCREENS = [
    ("home", "One home for all your pages", "#ffe5a6", STRIPES),
    ("watch", "Your paper journal, live if you like", "#f6d6cb", DOTS.format("#8e7bd8")),
    ("canvas", "Your digital journal, no desk needed", "#dde5bf", GINGHAM),
    ("planner", "A planner you can decorate", "#cfe6ea", STRIPES),
    ("materials", "Know what you have left", "#e0d8ff", GINGHAM),
    ("feed", "See what every page is made with", "#ffe5a6", DOTS.format("#6fafb8")),
    ("drawer", "Show off your favorite pens", "#ffd3cf", STRIPES),
    ("year", "Look back on your year", "#dde5bf", DOTS.format("#8e7bd8")),
]  # Google Play takes eight at most
# For a 7 and a 10 inch tablet, the same for both: from `screens/tablet-….webp`.
TABLET = ("home", "watch", "canvas", "planner", "materials", "feed", "drawer", "stats")
STYLE = f"""
@font-face {{ font-family: Jakarta; src: url(file://{ROOT}/site/static/fonts/PlusJakartaSans.woff2); font-weight: 200 800; }}
@font-face {{ font-family: Caveat; src: url(file://{ROOT}/site/static/fonts/Caveat.woff2); font-weight: 400 700; }}
* {{ box-sizing: border-box; margin: 0; }}
body {{ color: #2b211b; font-family: Jakarta; position: relative; overflow: hidden; }}
h1 {{ font-weight: 800; letter-spacing: -.025em; line-height: 1.08; text-wrap: balance; }}
.dots {{ position: absolute; inset: 0; background: radial-gradient(#2b211b1f 3px, #0000 3.5px) 0 0 / 54px 54px; }}
.phone {{ position: absolute; border: solid #2b211b; background: #f3efe8; overflow: hidden; box-shadow: 0 24px 60px #4a342040; }}
.phone img {{ width: 100%; display: block; }}
.tape {{ position: absolute; opacity: .94; clip-path: polygon(0 0,2% 25%,0 50%,2% 75%,0 100%,100% 100%,98% 75%,100% 50%,98% 25%,100% 0); }}
svg {{ display: block; }}
"""


def draw(name: str, width: int, height: int, paper: str, body: str) -> None:
    page = (
        f'<!doctype html><meta charset=utf-8><style>{STYLE}</style>'
        f'<body style="width:{width}px;height:{height}px;background:{paper}">'
        f"<div class=dots></div>{body}</body>"
    )
    with tempfile.TemporaryDirectory() as folder:
        file, shot = Path(folder, "page.html"), Path(folder, "shot.png")
        file.write_text(page)
        command = [
            CHROME, "--headless=new", "--hide-scrollbars", "--allow-file-access-from-files",
            f"--user-data-dir={folder}/chrome", "--virtual-time-budget=4000",
            f"--window-size={width},{height + 200}", f"--screenshot={shot}", f"file://{file}",
        ]  # fmt: skip
        subprocess.run(command, check=True, capture_output=True, timeout=60)
        with Image.open(shot) as image:
            # Google Play takes no transparency here.
            image.convert("RGB").crop((0, 0, width, height)).save(
                HERE / name, optimize=True, quality=90 if width == 1440 else 93, subsampling=0
            )


def screen(name: str) -> str:
    return f"file://{HERE}/screens/{name}.webp"


def main() -> None:
    for number, (name, words, paper, tape) in enumerate(SCREENS, 1):
        lean = -2.2 if number % 2 else 2.2
        draw(
            f"phone-{number}-{name}.jpg", 1080, 1920, paper,
            f'<h1 style="position:absolute;top:96px;left:70px;right:70px;text-align:center;'
            f'font-size:88px">{words}</h1>'
            f'<div class=phone style="left:140px;top:384px;width:800px;height:1760px;'
            f'border-width:16px;border-radius:92px;transform:rotate({lean / 2}deg)">'
            f'<img src="{screen(name)}"></div>'
            f'<div class=tape style="top:350px;left:{120 if number % 2 else 690}px;width:270px;'
            f'height:72px;transform:rotate({lean * 4}deg);background:{tape}"></div>',
        )  # fmt: skip
    words_of = {name: rest for name, *rest in SCREENS}
    words_of["stats"] = words_of["year"]
    for number, name in enumerate(TABLET, 1):
        words, paper, tape = words_of[name]
        side = "left:90px" if number % 2 else "right:90px"
        draw(
            f"tablet-{number}-{name}.jpg", 1440, 2560, paper,
            f'<h1 style="position:absolute;top:130px;left:60px;right:60px;text-align:center;'
            f'font-size:92px">{words}</h1>'
            f'<div class=phone style="left:120px;top:420px;width:1200px;height:1909px;'
            f'border-width:22px;border-radius:64px">'
            f'<img src="{screen("tablet-" + name)}"></div>'
            f'<div class=tape style="top:378px;{side};width:320px;height:84px;'
            f'transform:rotate({-7 if number % 2 else 7}deg);background:{tape}"></div>',
        )  # fmt: skip
    fan = "".join(
        f'<div class=phone style="left:{x}px;top:{y}px;width:210px;height:460px;border-width:6px;'
        f'border-radius:27px;transform:rotate({turn}deg)"><img src="{screen(name)}"></div>'
        for name, x, y, turn in (("watch", 520, 120, -8), ("planner", 772, 118, 8), ("canvas", 646, 62, 0))
    )
    draw(
        "feature-graphic.png", 1024, 500, "#ffd97f",
        f'<div style="position:absolute;left:64px;top:92px;width:430px">'
        f'<div style="width:104px;margin-bottom:22px">{SNAIL}</div>'
        f'<h1 style="font-size:54px">One home for all your pages</h1>'
        f'<div style="font:600 34px/1 Caveat;margin-top:18px">paper, digital, and a planner</div>'
        f"</div>{fan}",
    )  # fmt: skip
    icon = ROOT / "mobile/apps/journal/ios/Runner/Assets.xcassets/AppIcon.appiconset"
    with Image.open(icon / "Icon-App-1024x1024@1x.png") as image:
        image.convert("RGB").resize((512, 512), Image.Resampling.LANCZOS).save(HERE / "icon-512.png")


if __name__ == "__main__":
    main()
