"""Logi, the snailoger: the mascot for people who use snailog. An SVG and a clear PNG of each pose, and one sheet.

    backend/.venv/bin/python marketing/mascot/make.py

Needs Google Chrome.
"""

import re
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
LOGO = (ROOT / "site/templates/snail.svg").read_text()
SPIRAL = re.search(r'd="(M25\.0 21\.5[^"]+)"', LOGO).group(1)

INK, SKIN, CREAM = "#2b211b", "#f6c98b", "#ffe9cf"
ORANGE, AMBER, CORAL, GREEN, BLUE, LILAC = "#f58a1f", "#f5b63f", "#f2937e", "#8fae6b", "#6fafc8", "#a08be0"
STAR = "M0-11l3.2 7 7.6.8-5.7 5.1 1.7 7.5L0 5.6l-6.8 3.8 1.7-7.5-5.7-5.1 7.6-.8z"
HEART = "M0 9C-14-1-9-11-3-9q2 1 3 3 1-2 3-3C9-11 14-1 0 9z"


def at(x, y, body, turn=0, size=1):
    return f'<g transform="translate({x} {y}) rotate({turn}) scale({size})">{body}</g>'


def svg(body):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 260 260" fill="none" stroke="{INK}" '
        f'stroke-width="8" stroke-linecap="round" stroke-linejoin="round">{body}</svg>'
    )


def shell(x, y, r, color, stickers=True):
    marks = ""
    if stickers:
        marks = (
            f'<g stroke="none">{at(x - r * .66, y - r * .28, f"""<path d="{STAR}" fill="#fff"/>""", -14, r / 70)}'
            f'{at(x + r * .1, y + r * .74, f"""<path d="{HEART}" fill="#fff"/>""", 8, r / 74)}</g>'
        )
    spiral = f'<path d="{SPIRAL}" transform="translate({x} {y}) scale({r / 18}) translate(-24.5 -20.5)" stroke="{CREAM}" stroke-width="2.7"/>'
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{color}"/>{spiral}{marks}'


def arm(d, color=SKIN):
    return f'<path d="{d}" stroke-width="24"/><path d="{d}" stroke="{color}" stroke-width="10"/>'


def cheeks(*spots):
    return "".join(f'<ellipse cx="{x}" cy="{y}" rx="8" ry="5.5" fill="{CORAL}" stroke="none"/>' for x, y in spots)


def feelers(roots, tips, awake=True):
    out = ""
    for (a, b), (x, y) in zip(roots, tips):
        out += f'<path d="M{a} {b}L{x} {y}"/>'
        if awake:
            out += f'<circle cx="{x}" cy="{y}" r="13" fill="{INK}" stroke="none"/><circle cx="{x + 4}" cy="{y - 4}" r="4.2" fill="#fff" stroke="none"/>'
        else:
            out += f'<circle cx="{x}" cy="{y}" r="11" fill="{SKIN}" stroke-width="6"/><path d="M{x - 6} {y}q6 6 12 0" stroke-width="4"/>'
    return out


def pencil(x, y, turn):
    return at(
        x, y,
        f'<path d="M-8-40H8V20L0 42-8 20z" fill="{AMBER}" stroke-width="6"/><path d="M-8-40H8v10H-8z" fill="{CORAL}" stroke-width="6"/>'
        f'<path d="M-5 20H5L0 34z" fill="{CREAM}" stroke="none"/>', turn,
    )  # fmt: skip


def journal(x, y, turn=0):
    return at(
        x, y,
        f'<rect x="-29" y="-33" width="58" height="66" rx="7" fill="{LILAC}" stroke-width="7"/><path d="M-17-32v64" stroke-width="5"/>'
        f'<path d="{HEART}" transform="translate(7 -2)" fill="#fff" stroke="none"/>', turn,
    )  # fmt: skip


def roll(x, y, color, w=62, h=25):
    lines = "".join(f'<path d="M{i} {-h / 2 + 4}l-6 {h - 8}" stroke="#fff" stroke-opacity=".6" stroke-width="5"/>' for i in range(int(-w / 2 + 14), int(w / 2 - 4), 13))
    return at(x, y, f'<rect x="{-w / 2}" y="{-h / 2}" width="{w}" height="{h}" rx="6" fill="{color}" stroke-width="6"/>{lines}')


def snail(front, color=ORANGE, awake=True, mouth="M160 124q10 11 20 0", behind=""):
    """The snail that stands up: the same ink, skin and shell as the logo, with hands."""
    body = (
        "M14 246C48 244 54 220 88 218L122 218C134 216 138 198 136 180C134 164 120 152 120 120"
        "C120 90 142 74 170 74C198 74 220 90 220 120C220 152 206 164 206 182C206 208 212 246 180 246Z"
    )
    tips = ((148, 32), (192, 32)) if awake else ((138, 44), (204, 46))
    return svg(
        behind + feelers(((156, 78), (184, 78)), tips, awake) + f'<path d="{body}" fill="{SKIN}"/>'
        + shell(82, 162, 58, color) + cheeks((145, 121), (195, 121)) + f'<path d="{mouth}" stroke-width="6"/>' + front
    )  # fmt: skip


def write():
    return snail(journal(180, 194, -6) + arm("M146 178Q142 198 158 202") + pencil(214, 162, 32) + arm("M206 190Q236 192 222 158"))


def hoard():
    pile = roll(182, 208, GREEN, 68) + roll(180, 183, CORAL, 62) + roll(184, 158, BLUE, 56)
    return snail(pile + arm("M144 186Q136 216 156 220") + arm("M206 186Q230 212 210 220"), mouth="M160 122q10 9 20 0")


def cheer():
    bits = "".join(
        f'<rect x="{x}" y="{y}" width="12" height="7" rx="2" fill="{c}" stroke="none" transform="rotate({t} {x} {y})"/>'
        for x, y, c, t in ((30, 60, CORAL, 30), (66, 34, GREEN, -20), (104, 60, LILAC, 50), (112, 18, AMBER, 10), (232, 24, CORAL, -40), (240, 74, BLUE, 25), (24, 98, BLUE, -35))
    )
    laugh = f'<path d="M157 120h26q-2 18-13 18t-13-18z" fill="{CORAL}" stroke-width="6"/>'
    return snail(laugh + arm("M142 180Q122 160 118 136") + arm("M202 180Q230 164 236 134"), mouth="M157 120h26", behind=bits)


def sleep():
    zs = "".join(f'<path d="M{x} {y}h{s}l-{s} {s}h{s}" stroke-width="5"/>' for x, y, s in ((76, 66, 18), (100, 40, 13), (118, 20, 9)))
    return snail(journal(176, 200, 5) + arm("M146 182Q142 206 162 208") + arm("M204 184Q214 206 194 210"), awake=False, mouth="M166 124q4 4 8 0", behind=zs)


def bonsai():
    tree = (
        f'<path d="M180 200q-12-16 2-30q8-8 2-18" stroke-width="17"/><path d="M180 200q-12-16 2-30q8-8 2-18" stroke="#a8693a" stroke-width="7"/><g fill="{GREEN}" stroke-width="6">'
        f'<ellipse cx="160" cy="176" rx="15" ry="8"/><ellipse cx="190" cy="154" rx="24" ry="12"/></g><path d="M154 198h52l-7 22h-38z" fill="{CORAL}" stroke-width="7"/>'
    )
    return snail(tree + arm("M144 188Q138 214 158 216") + arm("M206 188Q224 212 204 216"), GREEN)


def fishing():
    rod = f'<path d="M206 210L246 92" stroke-width="7"/><path d="M246 92V186" stroke-width="3"/>'
    fish = at(246, 202, f'<path d="M0-16q13 14 0 30l8 10h-16l8-10q-13-16 0-30z" fill="{AMBER}" stroke-width="5"/>')
    return snail(rod + fish + arm("M144 184Q144 208 166 206") + arm("M200 184Q222 186 214 190"), BLUE)


def hello():
    lines = '<path d="M248 120q6 7 5 17M236 104q4 1 7 4" stroke-width="5"/>'
    return snail(journal(166, 200, -6) + arm("M144 182Q138 206 156 210") + arm("M202 184Q230 170 230 134") + lines)


def winner():
    cup = (
        f'<path d="M156 160q-16 0-14 14t18 14M200 160q16 0 14 14t-18 14" stroke-width="6"/>'
        f'<path d="M154 152h48q0 40-18 46v12h12v12h-36v-12h12v-12q-18-6-18-46z" fill="{AMBER}" stroke-width="7"/>'
        + at(178, 173, f'<path d="{STAR}" fill="#fff" stroke="none"/>')
    )
    return snail(cup + arm("M140 188Q136 214 156 212") + arm("M208 188Q222 212 200 212"))


def empty():
    page = (
        '<path d="M178 166q-22-12-46-4v50q24-8 46 4q22-12 46-4v-50q-24-8-46 4z" fill="#fff" stroke-width="7"/><path d="M178 166v50" stroke-width="5"/>'
    )
    ask = f'<g stroke="{ORANGE}" stroke-width="8"><path d="M224 56q0-14 13-14t13 13q0 9-13 14v7"/><path d="M237 92v.1"/></g>'
    return snail(page + ask + arm("M138 190Q130 214 146 214") + arm("M210 188Q230 210 212 214"), mouth="M163 127h14")


PICTURES = {
    "logi-nulis": (write, "Menulis"), "logi-halo": (hello, "Halo!"), "logi-sorak": (cheer, "Halaman jadi!"), "logi-juara": (winner, "Juara tantangan"),
    "logi-kosong": (empty, "Masih kosong"), "logi-borong": (hoard, "Borong washi"), "logi-tidur": (sleep, "Besok lanjut"),
    "logi-bonsai": (bonsai, "Logi bonsai"), "logi-mancing": (fishing, "Logi mancing"),
}  # fmt: skip


def shoot(page, out, width, height, clear=False):
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder, "page.html")
        file.write_text("<!doctype html><meta charset=utf-8><style>body{margin:0}svg{display:block}</style>" + page)
        command = [CHROME, "--headless=new", "--hide-scrollbars", "--allow-file-access-from-files", f"--user-data-dir={folder}/chrome",
                   "--virtual-time-budget=4000", f"--window-size={width},{height}", f"--screenshot={out}", f"file://{file}"]  # fmt: skip
        if clear:
            command.insert(2, "--default-background-color=00000000")
        subprocess.run(command, check=True, capture_output=True, timeout=60)


def main():
    cells, shots = [], []
    for name, (draw, label) in PICTURES.items():
        art = draw()
        (HERE / f"{name}.svg").write_text(art + "\n")
        shots.append((f'<div style="width:1024px;height:1024px">{art}</div>', HERE / f"{name}.png", 1024, 1024, True))
        cells.append(f"<figure>{art}<figcaption>{label}</figcaption></figure>")
    style = f"""<style>@font-face{{font-family:J;src:url(file://{ROOT}/site/static/fonts/PlusJakartaSans.woff2);font-weight:200 800}}
body{{background:#f3eee7;font:700 26px J;color:{INK};width:1600px;height:830px}}div{{display:flex;justify-content:center;gap:28px;padding:36px 40px 0}}
figure{{margin:0;background:#fff;border-radius:32px;padding:26px;text-align:center}}.big svg{{width:300px}}.small svg{{width:228px}}figcaption{{margin-top:14px}}.small{{font-size:21px}}</style>"""
    shots.append((f"{style}<div class=big>{''.join(cells[:4])}</div><div class=small>{''.join(cells[4:])}</div>", HERE / "lembar.png", 1600, 830, False))
    with ThreadPoolExecutor(3) as pool:
        list(pool.map(lambda shot: shoot(*shot), shots))


main()
