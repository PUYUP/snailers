"""
The app goes on without a connection by the same rules as the server. So that they stay the
same, a day with the collection is played here and written down in `CASES`: what was asked, and
what the server said. The app's tests play it again on the phone's side and expect the same.

When this fails the rules have changed: run it with `KEEP=1`, and then the app's
`kept_rules_test.dart`.
"""

import datetime as dt
import json
import os
import re
import uuid
from pathlib import Path
from typing import Any
from urllib.parse import urlencode

import pytest
from django.utils import timezone
from rest_framework.test import APIClient

from tests.device import uploaded
from tests.test_collection import API, client, jpeg_with_gps  # noqa: F401 (fixtures)

# ruff: noqa: F811 (fixtures)

CASES = (
    Path(__file__).resolve().parents[2]
    / "mobile/packages/snailog_core/test/support/offline_cases.json"
)
DAY = dt.datetime(2026, 12, 29, 1, tzinfo=dt.UTC)
_TIME = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[.\d]*(Z|[+-]\d\d:\d\d)")


def an_id(number: int) -> str:
    return str(uuid.UUID(f"0197{number:08x}70008000{number:012x}"[:32]))


def plain(value: Any, key: str = "") -> Any:
    """An answer without what's different each time: addresses, and seconds."""
    if isinstance(value, dict):
        return {name: plain(each, name) for name, each in value.items() if name != "updated_at"}
    if isinstance(value, list):
        rows = [plain(each, key) for each in value]
        return sorted(rows) if key == "tags" else rows
    if key in ("image", "thumbnail", "cover_photo", "share_url", "next") and value:
        return "there"
    if isinstance(value, str) and _TIME.fullmatch(value):
        at = dt.datetime.fromisoformat(value).astimezone(dt.UTC)
        return at.strftime("%Y-%m-%dT%H:%M")
    return value


class Play:
    def __init__(self, client: APIClient, monkeypatch: pytest.MonkeyPatch) -> None:
        self.client = client
        self.minute, self.ticks = 0, 0
        self.steps: list[dict[str, Any]] = []
        monkeypatch.setattr("django.utils.timezone.now", self.now)

    def now(self) -> dt.datetime:
        """Each request a minute later, and never twice the same."""
        self.ticks += 1
        return DAY + dt.timedelta(minutes=self.minute, microseconds=self.ticks)

    def __call__(self, method: str, path: str, body: Any = None, **query: Any) -> Any:
        self.minute += 1
        step = {"at": plain(self.now().isoformat()), "method": method, "path": path}
        if query:
            step["query"] = {name: str(value).lower() for name, value in query.items()}
        sent = body
        if path.endswith("/photos/"):  # the phone has the picture itself
            step["aspect_ratio"] = 40 / 30
            sent = {**body, "photo": uploaded(self.client, jpeg_with_gps((40, 30)))}
        if body is not None:
            step["body"] = body
        url = f"{API}{path}" + (f"?{urlencode(step['query'])}" if query else "")
        answer = self.client.generic(
            method,
            url,
            json.dumps(sent) if body is not None else "",
            content_type="application/json",
        )
        step["status"] = answer.status_code
        if answer.content:
            step["answer"] = plain(answer.json())
        self.steps.append(step)
        return answer.json() if answer.content else None


SHEET, SHEET_CAT, SHEET_DOG, OLD, NEW = map(an_id, range(1, 6))
PEN, PEN_PART, WASHI, WASHI_PART = map(an_id, range(10, 14))
JOURNAL, WISH, GONE, GLUE, PAPER = map(an_id, range(20, 25))
CAT_USED, PEN_USED, TAKEN_BACK, GLUE_1, GLUE_2 = map(an_id, range(30, 35))
FRONT, BACK, PAGE = map(an_id, range(40, 43))


def before(do: Play) -> None:
    """What was there when the phone still had a connection."""
    do(
        "POST",
        "/items/",
        {
            "id": SHEET,
            "kind": "consumable",
            "name": "Kucing & Kawan",
            "unit": "lembar",
            "description": "Stiker lucu",
            "tags": ["#Stiker", "kucing"],
            "parts": [
                {"id": SHEET_CAT, "name": "Kucing"},
                {"id": SHEET_DOG, "name": "Anjing", "per_unit": 2},
            ],
            "visibility": "unlisted",
        },
    )
    old = {"id": OLD, "units": 3, "acquired_on": "2026-11-12", "unit_price": "15000"}
    do("POST", f"/items/{SHEET}/lots/", {**old, "currency": "idr", "place": "Toko A"})
    do("POST", f"/items/{SHEET}/lots/", {"id": NEW, "units": 2, "acquired_on": "2026-11-20"})
    do(
        "POST",
        "/items/",
        {"id": PEN, "part_id": PEN_PART, "kind": "durable", "name": "Pena", "purchase": {}},
    )
    washi = {"id": WASHI, "part_id": WASHI_PART, "kind": "consumable", "name": "Washi sakura"}
    do("POST", "/items/", {**washi, "purchase": {"units": 2, "place": "Bandung"}})
    used = [
        {"id": CAT_USED, "material": SHEET, "part": SHEET_CAT, "quantity": 2},
        {"id": PEN_USED, "material": PEN, "note": "judul"},
    ]
    journal = {"id": JOURNAL, "kind": "creation", "name": "Jurnal Selasa", "materials": used}
    do("POST", "/items/", {**journal, "visibility": "public", "minutes_spent": 30})
    do("POST", "/items/", {"id": WISH, "kind": "consumable", "name": "Kit", "status": "wanted"})
    do("POST", "/items/", {"id": GONE, "kind": "durable", "name": "Gunting lama"})
    do("PATCH", f"/items/{GONE}/", {"archived": True})
    do("POST", "/items/", {"id": PAPER, "kind": "consumable", "name": "Kertas"})
    back = {"id": TAKEN_BACK, "creation": JOURNAL, "material": WASHI, "quantity": 1}
    do("POST", "/usages/", back)
    do("POST", f"/usages/{TAKEN_BACK}/reverse/", {"note": "lepas"})
    # Ten bottles, six used within a month: the four that are left last three weeks.
    glue = {"id": GLUE, "kind": "consumable", "name": "Lem", "purchase": {"units": 10}}
    do("POST", "/items/", {**glue, "occurred_at": "2026-11-20T02:00:00Z"})
    for number, day in ((GLUE_1, "2026-12-02"), (GLUE_2, "2026-11-25")):
        usage = {"id": number, "creation": JOURNAL, "material": GLUE, "quantity": 3}
        do("POST", "/usages/", {**usage, "occurred_at": f"{day}T02:00:00Z"})
    do("POST", f"/items/{SHEET}/photos/", {"id": FRONT, "caption": "depan"})
    do("POST", f"/items/{SHEET}/photos/", {"id": BACK})


def without_a_connection(do: Play) -> None:
    """All there is to do, right and wrong."""
    new = map(an_id, range(100, 200))

    # Adding things.
    stickers, one, two, bought = (next(new) for _ in range(4))
    purchase = {"id": bought, "units": 2, "unit_price": "7500.5", "currency": "idr"}
    kind = {"kind": "consumable"}
    do(
        "POST",
        "/items/",
        {
            **kind,
            "id": stickers,
            "name": "Bunga",
            "parts": [{"id": one, "name": "Mawar"}, {"id": two, "name": "Melati", "per_unit": 3}],
            "tags": ["#Bunga", " stiker ", "stiker"],
            "status": "wanted",
            "purchase": purchase,
        },
    )
    tape, tape_part = next(new), next(new)
    do("POST", "/items/", {**kind, "id": tape, "part_id": tape_part, "name": "Selotip"})
    brush, brush_part = next(new), next(new)
    wanted = {"id": brush, "part_id": brush_part, "kind": "durable", "name": "Kuas"}
    do("POST", "/items/", {**wanted, "status": "wanted", "description": "yang kecil"})
    page, page_part = next(new), next(new)
    made = {"id": page, "part_id": page_part, "kind": "creation", "name": "Di kereta"}
    cat = {"material": SHEET, "part": SHEET_CAT}
    materials = [
        {**cat, "id": next(new), "quantity": 1},
        {"material": PEN, "id": next(new), "note": "bingkai"},
        {"material": WASHI, "id": next(new), "quantity": 1},
    ]
    dressed = {"pack": "sakura", "minutes_spent": 45, "visibility": "public", "sensitive": True}
    do("POST", "/items/", {**made, **dressed, "materials": materials})
    for wrong in (
        {**made, "materials": [{**cat, "quantity": 99}]},
        {**made, "materials": [{"material": SHEET, "quantity": 1}]},
        {**made, "materials": [{"material": an_id(999), "quantity": 1}]},
        {**made, "materials": [{"material": WASHI, "part": SHEET_CAT, "quantity": 1}]},
        {**made, "status": "wanted"},
        {**made, "purchase": {}},
        {**made, "parts": [{"name": "x"}]},
        {**wanted, "parts": [{"name": "x"}]},
        {**wanted, "minutes_spent": 5},
        {**wanted, "pack": "sakura"},
        {**wanted, "materials": [{**cat, "quantity": 1}]},
    ):
        do("POST", "/items/", {**wrong, "id": next(new), "part_id": next(new)})

    # Changing them.
    sheet = f"/items/{SHEET}/"
    changed = {"name": "Kucing vol. 1", "tags": ["lucu", "stiker"], "visibility": "private"}
    do("PATCH", sheet, {**changed, "unit": "lembar"})
    do("PATCH", sheet, changed)
    do("PATCH", sheet, {"visibility": "public", "shared_acquisition_fields": ["price", "date"]})
    do("PATCH", sheet, {"status": "wanted"})
    do("PATCH", sheet, {"minutes_spent": 5})
    do("PATCH", sheet, {"pack": "sakura"})
    do("PATCH", sheet, {"buy_again": True})
    do("PATCH", f"/items/{page}/", {"buy_again": True})
    do("PATCH", f"/items/{page}/", {"status": "wanted"})
    do("PATCH", f"/items/{page}/", {"minutes_spent": 50, "pack": "", "archived": True})
    do("PATCH", f"/items/{page}/", {"archived": False, "sensitive": False})
    do("PATCH", f"/items/{tape}/", {"status": "wanted"})
    do("PATCH", f"/items/{GONE}/", {"archived": False, "status": "broken"})
    do("PATCH", f"/items/{an_id(999)}/", {"name": "x"})

    # Buying.
    do("POST", f"{sheet}lots/", {"id": next(new), "acquired_on": "2026-12-28", "notes": "lagi"})
    do("POST", f"/items/{WISH}/lots/", {"id": next(new), "units": 4, "place_url": "https://a.id/x"})
    do("POST", f"/items/{brush}/lots/", {"id": next(new), "reason": "yang lama rontok"})
    do("POST", f"/items/{page}/lots/", {"id": next(new)})
    do("PATCH", f"/lots/{OLD}/", {"unit_price": "14000", "place": "Toko B", "currency": "IDR"})
    do("PATCH", f"/lots/{OLD}/", {"place": "Toko B"})
    do("PATCH", f"/lots/{NEW}/", {"acquired_on": None, "reason": "hadiah"})

    # Using.
    usages = "/usages/"
    into = {"creation": JOURNAL}
    first = next(new)
    do("POST", usages, {**into, **cat, "id": first, "quantity": 3, "note": "sampul"})
    do("POST", usages, {**into, "material": SHEET, "id": next(new), "quantity": 1})
    do("POST", usages, {**into, **cat, "id": next(new), "quantity": 4})
    do("POST", usages, {**into, **cat, "id": next(new)})
    do("POST", usages, {**into, "material": PEN, "id": next(new)})
    do("POST", usages, {**into, "material": PEN, "id": next(new), "quantity": 1})
    last = next(new)
    do("POST", usages, {**into, "material": WASHI, "id": last, "quantity": 1})
    do("POST", usages, {**into, "material": WASHI, "id": next(new), "quantity": 1})
    do("POST", usages, {**into, "material": JOURNAL, "id": next(new), "quantity": 1})
    do("POST", usages, {"creation": SHEET, "material": PEN, "id": next(new)})
    do("POST", usages, {"creation": page, "material": JOURNAL, "id": next(new), "quantity": 1})
    do("POST", usages, {**into, "material": page, "id": next(new), "quantity": 1})
    do("POST", usages, {**into, "material": GONE, "id": next(new)})
    do("POST", usages, {**into, "material": an_id(999), "id": next(new)})
    do("POST", usages, {**into, "material": GLUE, "part": SHEET_CAT, "id": next(new)})
    do("POST", f"/usages/{first}/reverse/", {"note": "lepas"})
    do("POST", f"/usages/{first}/reverse/", {})
    do("POST", f"/usages/{last}/reverse/", {})
    do("POST", f"/usages/{PEN_USED}/reverse/", {})
    do("POST", f"/usages/{an_id(999)}/reverse/", {})

    # Counting.
    count = f"{sheet}adjustments/"
    do("POST", count, {"part": SHEET_DOG, "delta": -2, "reason": "lost", "note": "tumpah"})
    do("POST", count, {"part": SHEET_DOG, "delta": 3})
    do("POST", count, {"part": SHEET_DOG, "delta": 0})
    do("POST", count, {"part": SHEET_DOG, "delta": 2, "reason": "lost"})
    do("POST", count, {"part": SHEET_DOG, "delta": -99})
    do("POST", count, {"part": WASHI_PART, "delta": 1})
    do("POST", count, {"delta": 1})
    do("POST", f"/items/{WASHI}/adjustments/", {"delta": -2})
    do("POST", f"/items/{WASHI}/adjustments/", {"delta": 1, "note": "ketemu lagi"})
    do("POST", f"/items/{PEN}/adjustments/", {"delta": 1})
    do("POST", f"/items/{JOURNAL}/adjustments/", {"delta": 1})

    # Designs.
    do("POST", f"{sheet}parts/", {"id": next(new), "name": "Burung", "per_unit": 4})
    do("PATCH", f"/parts/{SHEET_DOG}/", {"name": "Anjing putih"})
    do("PATCH", f"/parts/{SHEET_DOG}/", {"name": "Anjing putih"})
    do("PATCH", f"/parts/{WASHI_PART}/", {"name": "Garis"})
    do("POST", f"/items/{WASHI}/parts/", {"id": next(new), "name": "Garis"})
    do("POST", f"/items/{PEN}/parts/", {"id": next(new), "name": "Biru"})
    do("PATCH", f"/items/{tape}/", {"status": "active"})
    do("POST", f"/items/{tape}/parts/", {"id": tape_part, "name": "Garis"})
    do("POST", f"/items/{tape}/parts/", {"id": next(new), "name": "Polos", "per_unit": 2})

    # Photos.
    photo = next(new)
    do("POST", f"{sheet}photos/", {"id": photo, "caption": "di meja"})
    do("POST", f"/items/{page}/photos/", {"id": PAGE})
    do("PATCH", f"/photos/{photo}/", {"position": 0})
    do("PATCH", f"/photos/{photo}/", {"caption": "di jendela", "position": 9})
    do("PATCH", f"/photos/{photo}/", {"caption": "di jendela"})
    do("DELETE", f"/photos/{FRONT}/")
    do("DELETE", f"/photos/{FRONT}/")


def look_around(do: Play) -> None:
    """Everything the pages ask for."""
    items = [row["id"] for row in do("GET", "/items/", page_size=100)["results"]]
    for query in (
        {"archived": True},
        {"archived": False, "page_size": 3},
        {"inventory": True},
        {"inventory": False},
        {"kind": "consumable"},
        {"kind": "durable", "status": "active"},
        {"status": "wanted"},
        {"status": "used_up"},
        {"retired": True},
        {"retired": False, "inventory": True},
        {"draft": False},
        {"draft": True},
        {"wishlist": True},
        {"wishlist": False, "inventory": True},
        {"low": True},
        {"usable": True},
        {"tag": "#STIKER"},
        {"tag": "stik"},
        {"q": "KU"},
        {"q": "lucu"},
        {"visibility": "public"},
        {"visibility": "public", "inventory": True},
        {"module": "journaling", "q": "e"},
        {"module": "bonsai"},
    ):
        do("GET", "/items/", **query)
        do("GET", "/items/count/", **{k: v for k, v in query.items() if k != "page_size"})
    for pk in (*items, an_id(999)):
        do("GET", f"/items/{pk}/")
        do("GET", f"/items/{pk}/history/", page_size=100)
        do("GET", f"/items/{pk}/used-in/")
        do("GET", f"/items/{pk}/materials/")
        do("GET", f"/items/{pk}/use/", utc_offset=420)


def add_up(client: APIClient) -> list[dict[str, Any]]:
    """What "My stats" says of several periods; the phone works it out by itself too."""
    asked: list[dict[str, Any]] = [
        {"utc_offset": 0},
        {"utc_offset": 420},
        {"utc_offset": 420, "start": "2026-12-01", "end": "2026-12-31"},
        {"utc_offset": -300, "start": "2026-11-12", "end": "2026-11-25"},
        {"utc_offset": 0, "start": "2026-01-01", "end": "2026-12-31"},
        {"utc_offset": 0, "start": "2020-01-01", "end": "2026-12-31"},
        {"utc_offset": 0, "module": "bonsai"},
    ]
    return [
        {
            "query": query,
            "at": plain(timezone.now().isoformat()),
            "answer": plain(client.get("/api/v1/stats/", {"module": "journaling", **query}).json()),
        }
        for query in asked
    ]


@pytest.mark.django_db
def test_the_app_goes_by_the_same_rules(client, monkeypatch):
    do = Play(client, monkeypatch)
    before(do)
    assert {step["status"] for step in do.steps} <= {200, 201}, do.steps
    do.minute += 10
    do.steps.clear()
    copy: dict[str, list[Any]] = {"items": [], "usages": [], "events": []}
    after, more = "", True
    while more:
        part = client.get(f"{API}/copy/", {"after": after} if after else {}).json()
        after, more = part["next"], part["more"]
        for name, rows in copy.items():
            rows += part[name]
    # Addresses of pictures are good for some hours; what's behind the `#` stays.
    kept = json.loads(re.sub(r'"https?://[^"#]*/media/[^"#]*#', '"https://x/#', json.dumps(copy)))
    sums = add_up(client)
    without_a_connection(do)
    done = len(do.steps)
    look_around(do)
    later = add_up(client)
    if os.environ.get("SHOW"):
        for step in do.steps[:done]:
            print(step["status"], step["method"], step["path"][:14], step.get("body"))
            print("    ", str(step.get("answer"))[:150])
    assert {step["status"] for step in do.steps} == {200, 201, 204, 400, 404}

    lines = [
        f'{{"copy": {json.dumps(kept, ensure_ascii=False)},',
        f'"done": {done}, "steps": [',
        ",\n".join(json.dumps(step, ensure_ascii=False) for step in do.steps),
        "],",
        f'"stats": {json.dumps(sums, ensure_ascii=False)},',
        f'"stats_later": {json.dumps(later, ensure_ascii=False)}}}\n',
    ]
    cases = "\n".join(lines)
    if os.environ.get("KEEP"):
        CASES.write_text(cases)

    def steady(text: str) -> Any:
        """Pictures, events and whatever wasn't given an id have another one each time."""
        text = re.sub(r"#\w+", "#", text)
        return json.loads(re.sub(r'"01(?!970000)[0-9a-f-]{34}"', '""', text))

    assert steady(cases) == steady(CASES.read_text()), "run this with KEEP=1"
