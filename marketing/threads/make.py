"""The pictures for Threads, 1080x1350.

    backend/.venv/bin/python marketing/threads/make.py [name …]

Needs Google Chrome. The words that go with them are in README.md.
"""

import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SNAIL = (ROOT / "site/templates/snail.svg").read_text()
LOGI = (ROOT / "marketing/mascot/logi-borong.svg").read_text()
BRAND = (ROOT / "backend/templates/web/brand.html").read_text()
SHELL = BRAND[BRAND.index("<svg") : BRAND.index("</svg>") + 6]
WATCH = f"file://{ROOT}/store/google-play/screens/watch.webp"

STRIPES = "repeating-linear-gradient(115deg,#f2937e 0 18px,#f7b5a5 18px 36px)"
AMBER = "repeating-linear-gradient(115deg,#f5b63f 0 18px,#f9d58e 18px 36px)"
LILAC = "radial-gradient(#fff 6px,#0000 7px) 0 0/32px 32px #8e7bd8"
GREEN = "repeating-linear-gradient(90deg,#8fae6b 0 16px,#b4cb98 16px 32px)"

STYLE = f"""
@font-face {{ font-family: Jakarta; src: url(file://{ROOT}/site/static/fonts/PlusJakartaSans.woff2); font-weight: 200 800; }}
@font-face {{ font-family: Caveat; src: url(file://{ROOT}/site/static/fonts/Caveat.woff2); font-weight: 400 700; }}
* {{ box-sizing: border-box; margin: 0; }}
body {{ width: 1080px; height: 1350px; color: #2b211b; font-family: Jakarta; position: relative; overflow: hidden; }}
.dots {{ position: absolute; inset: 0; background: radial-gradient(#2b211b1c 3px, #0000 3.5px) 0 0 / 54px 54px; }}
.at {{ position: absolute; }}
h1 {{ font-weight: 800; font-size: 92px; letter-spacing: -.03em; line-height: 1.08; }}
.hand {{ font: 700 72px/1.1 Caveat; }}
.paper {{ position: absolute; background: #fff; border-radius: 14px; box-shadow: 0 18px 46px #4a342030; }}
.tape {{ position: absolute; height: 58px; opacity: .94; clip-path: polygon(0 0,2% 25%,0 50%,2% 75%,0 100%,100% 100%,98% 75%,100% 50%,98% 25%,100% 0); }}
.snail {{ display: block; }}
.sign {{ position: absolute; left: 0; right: 0; bottom: 56px; text-align: center; }}
.brand {{ display: inline-block; font-size: 50px; font-weight: 800; letter-spacing: -.03em; line-height: 1.2; white-space: nowrap; }}
.brand i {{ display: inline-block; font-style: normal; }}
.brand i:nth-of-type(1) {{ transform: rotate(-5deg); }} .brand i:nth-of-type(2) {{ transform: rotate(3deg); }}
.brand i:nth-of-type(3) {{ transform: rotate(-2deg); }} .brand i:nth-of-type(4), .brand i:nth-of-type(6) {{ transform: rotate(4deg); }}
.brand i:nth-of-type(5) {{ transform: rotate(-3deg); }}
.brand svg {{ width: .6em; height: .6em; vertical-align: -.045em; margin: 0 .03em; }}
"""


def tape(paint: str, left: int, top: int, width: int, turn: float) -> str:
    return f'<div class=tape style="left:{left}px;top:{top}px;width:{width}px;transform:rotate({turn}deg);background:{paint}"></div>'


def snail(left: int, top: int, width: int, extra: str = "") -> str:
    return f'<div class=at style="left:{left}px;top:{top}px;width:{width}px;{extra}">{SNAIL}</div>'


SIGN = f"<div class=sign>{BRAND}</div>"


def tebak() -> tuple[str, str]:
    return "#ffd97f", (
        f'<h1 class=at style="left:80px;right:80px;top:96px;text-align:center">Huruf “o” ini<br>punya rumah sendiri.</h1>'
        f'<div class=at style="left:240px;top:400px;width:600px;filter:drop-shadow(0 22px 34px #4a342040)">{SHELL}</div>'
        f'<p class="hand at" style="left:0;right:0;top:1090px;text-align:center;font-size:88px">s n a i l <span style="opacity:.35">_</span> g</p>'
        f'<p class=at style="left:0;right:0;top:1218px;text-align:center;font-size:36px;font-weight:600">Besok dia keluar.</p>'
    )


def sampai() -> tuple[str, str]:
    flag = "repeating-conic-gradient(#2b211b 0 25%,#fff 0 50%) 0 0/52px 52px"
    return "#f3efe8", (
        f'<h1 class=at style="left:80px;top:100px">Akhirnya sampai<br>di Play Store.</h1>'
        f'<p class="hand at" style="left:84px;top:350px;font-size:80px;color:#a34a0c">Maaf lama. Saya jalan kaki.</p>'
        f'<div class=at style="left:690px;top:590px;width:18px;height:440px;background:#2b211b;border-radius:9px"></div>'
        f'<div class=at style="left:708px;top:590px;width:260px;height:156px;background:{flag};border-radius:0 10px 10px 0"></div>'
        + snail(250, 706, 420)
        + tape(AMBER, -30, 1008, 1140, -0.6)
        + SIGN
    )


def washi() -> tuple[str, str]:
    def tile(color: str, number: str, words: str) -> str:
        return (
            f'<div style="background:{color};border-radius:34px;padding:30px 44px;display:flex;align-items:center;gap:36px">'
            f'<b style="font-size:104px;font-weight:800;letter-spacing:-.04em;line-height:1.1;min-width:200px">{number}</b>'
            f'<span style="font-size:44px;font-weight:600;line-height:1.25">{words}</span></div>'
        )

    return "#ffd3cf", (
        '<div class=paper style="left:76px;top:120px;width:928px;height:1040px;transform:rotate(-1deg);padding:92px 64px 0">'
        '<h1 style="font-size:76px;margin-bottom:44px">Statistik washi saya</h1>'
        '<div style="display:grid;gap:26px">'
        + tile("#e0d8ff", "47", "dipunya")
        + tile("#dde5bf", "3", "dipakai")
        + tile("#ffe5a6", "ya", "mau beli lagi besok?")
        + '</div><p class=hand style="margin-top:44px;font-size:66px">Ini investasi. Katanya.</p></div>'
        + tape(STRIPES, 380, 92, 320, -3)
        + SIGN
    )


def bingo() -> tuple[str, str]:
    cells = [
        "Stiker bagus disimpan “buat nanti”",
        "Halaman pertama masih kosong. Takut jelek",
        "Beli pulpen karena hitamnya “beda”",
        "Belum pernah menghabiskan satu washi pun",
        "",
        "Buku baru, padahal yang lama baru 4 halaman",
        "Punya gunting yang tidak boleh disentuh siapa pun",
        "Ada lem di siku. Entah sejak kapan",
        "Foto halamannya lebih lama dari bikinnya",
    ]
    colors = ["#ffe5a6", "#ffd3cf", "#dde5bf", "#e0d8ff", "#fff", "#cfe6ea", "#f6d6cb", "#ffe5a6", "#e0d8ff"]
    middle = f'<div style="width:190px">{SNAIL}</div><span style="font-size:27px">Gratis: suka jurnal</span>'
    grid = "".join(
        f'<div style="background:{color};border-radius:26px;display:grid;place-content:center;justify-items:center;gap:14px;'
        f'text-align:center;padding:20px;font-size:32px;font-weight:700;line-height:1.25;text-wrap:balance">{words or middle}</div>'
        for words, color in zip(cells, colors, strict=True)
    )
    return "#f3efe8", (
        '<h1 class=at style="left:0;right:0;top:76px;text-align:center">Bingo anak jurnal</h1>'
        '<p class="hand at" style="left:0;right:0;top:184px;text-align:center;font-size:58px;color:#a34a0c">Kena berapa? Jujur.</p>'
        f'<div class=at style="left:60px;top:290px;width:960px;height:900px;display:grid;grid-template-columns:repeat(3,1fr);grid-template-rows:repeat(3,1fr);gap:18px">{grid}</div>'
        + SIGN
    )


def resolusi() -> tuple[str, str]:
    row = '<li style="display:flex;gap:26px;padding:21px 0;border-bottom:3px solid #e2dace"><span style="color:#a34a0c">{}.</span><span>{}</span></li>'
    rows = [
        "Habiskan washi yang ada",
        "Jangan beli washi baru",
        "<s style='text-decoration-thickness:6px;text-decoration-color:#f2937e'>Nomor 2</s>",
        "Yang lucu tidak dihitung",
        "Yang diskon juga tidak",
        "Isi halaman pertama",
    ]
    return "#dde5bf", (
        '<div class=paper style="left:90px;top:112px;width:900px;height:1050px;transform:rotate(1deg);padding:92px 70px 0">'
        '<h1 style="font-size:88px">Resolusi 2027</h1>'
        '<ol class=hand style="list-style:none;padding:0;margin-top:26px;font-size:74px">'
        + "".join(row.format(number, words) for number, words in enumerate(rows, 1))
        + "</ol></div>"
        + tape(LILAC, 380, 82, 320, 3)
        + SIGN
    )


def live() -> tuple[str, str]:
    return "#e0d8ff", (
        '<h1 class=at style="left:76px;top:96px;font-size:76px">Live tanpa muka.<br>Tanpa suara. Tanpa mandi.</h1>'
        '<p class="hand at" style="left:80px;top:390px;width:420px;font-size:76px">Yang ditonton cuma halamannya.</p>'
        '<div class=at style="left:530px;top:370px;width:460px;height:1100px;border:12px solid #2b211b;border-radius:58px;overflow:hidden;transform:rotate(3deg);box-shadow:0 24px 60px #4a342050">'
        f'<img src="{WATCH}" style="width:100%;display:block"></div>'
        + snail(84, 850, 360)
        + f'<div class=at style="left:92px;bottom:72px">{BRAND}</div>'
    )


def kasus() -> tuple[str, str]:
    cat = (
        '<svg viewBox="0 0 100 100" style="width:{w}px;filter:drop-shadow(0 4px 5px #4a342055)"><path d="M18 14l20 14h24l20-14v44c0 20-14 30-32 30S18 78 18 58z" '
        'fill="{c}" stroke="#fff" stroke-width="7" paint-order="stroke" stroke-linejoin="round"/><g fill="#2b211b"><circle cx="38" cy="52" r="4.5"/><circle cx="62" cy="52" r="4.5"/>'
        '<path d="M46 62h8l-4 5z"/></g></svg>'
    )
    gone = '<div style="width:112px;height:112px;border:5px dashed #cdbfae;border-radius:30px"></div>'
    colors = ["#8fae6b", "#e57f73", "#a08be0", "#6fafb8", "#f5b63f"]
    sheet = "".join(
        gone if at in (7, 11, 13) else cat.format(w=112, c=colors[at % 5]) for at in range(20)
    )
    note = '<div class=paper style="left:{}px;top:{}px;width:{}px;background:{};transform:rotate({}deg);padding:30px 36px;border-radius:8px"><p style="font-size:30px;font-weight:700;opacity:.7">{}</p><p class=hand style="font-size:62px">{}</p></div>'
    return "#e9d3b4", (
        '<h1 class=at style="left:76px;top:80px;font-size:84px">Kasus:<br>hilangnya 3 stiker kucing</h1>'
        f'<div class=paper style="left:76px;top:330px;width:700px;height:560px;transform:rotate(-2deg);display:grid;grid-template-columns:repeat(5,112px);gap:18px;place-content:center">{sheet}</div>'
        + tape(STRIPES, 300, 300, 270, -5)
        + note.format(640, 760, 370, "#ffe5a6", 4, "Tersangka", "Saya.")
        + note.format(100, 940, 470, "#ffd3cf", -2, "Barang bukti", "3 halaman jurnal")
        + note.format(590, 1000, 410, "#dde5bf", 2, "Motif", "Lucu.")
        + SIGN
    )


def logi() -> tuple[str, str]:
    def row(label: str, words: str) -> str:
        return f'<div><p style="font-size:32px;font-weight:700;opacity:.7">{label}</p><p class=hand style="font-size:76px;color:#a34a0c">{words}</p></div>'

    return "#dde5bf", (
        '<h1 class=at style="left:0;right:0;top:92px;text-align:center;font-size:112px">Kenalkan, Logi.</h1>'
        '<div class=paper style="left:76px;top:806px;width:928px;height:378px;border-radius:34px;padding:58px 64px 0;'
        'display:grid;grid-template-columns:1fr 1fr;gap:26px 40px;align-content:start">'
        + row("Pekerjaan", "Snailoger")
        + row("Punya washi", "Banyak")
        + row("Rumah", "Dibawa")
        + row("Rencana memakainya", "Belum ada")
        + "</div>"
        + f'<div class=at style="left:226px;top:222px;width:620px">{LOGI}</div>'
        + SIGN
    )


PICTURES = {
    "1-tebak": tebak, "2-sampai": sampai, "3-washi": washi, "4-bingo": bingo,
    "5-resolusi": resolusi, "6-live": live, "7-kasus": kasus, "8-logi": logi,
}  # fmt: skip


def draw(name: str) -> None:
    paper, body = PICTURES[name]()
    page = f'<!doctype html><meta charset=utf-8><style>{STYLE}</style><body style="background:{paper}"><div class=dots></div>{body}'
    with tempfile.TemporaryDirectory() as folder:
        file, shot = Path(folder, "page.html"), Path(folder, "shot.png")
        file.write_text(page)
        command = [
            CHROME, "--headless=new", "--hide-scrollbars", "--allow-file-access-from-files",
            f"--user-data-dir={folder}/chrome", "--virtual-time-budget=4000",
            "--window-size=1080,1550", f"--screenshot={shot}", f"file://{file}",
        ]  # fmt: skip
        subprocess.run(command, check=True, capture_output=True, timeout=60)
        with Image.open(shot) as image:
            image.convert("RGB").crop((0, 0, 1080, 1350)).save(HERE / f"{name}.jpg", quality=93, subsampling=0, optimize=True)
    print(f"✓ {name}.jpg")


if __name__ == "__main__":
    for chosen in sys.argv[1:] or PICTURES:
        draw(chosen)
