"""Builds snailog.com into public/ (`make site`). Plain HTML: any static host will do.

Privacy and terms are the backend's own pages (backend/templates/legal/) in this site's
clothes, so the app, the server and the site never say different things.
"""

import os
import shutil
import sys
from pathlib import Path

import django
from django.conf import settings
from django.template import engines
from django.urls import path

HERE = Path(__file__).parent
BACKEND = HERE.parent / "backend"
OUT = Path(os.environ.get("OUT") or HERE / "public")

SITE = "https://snailog.com"
EMAIL = "hello@snailog.com"
OPERATOR = "The snailog team"
PLAY_URL = "https://play.google.com/store/apps/details?id=com.snailog.journal"

# address: (template, what a search result says about it)
PAGES = {
    "": ("home.html", "Your paper journal, digital journal and planner in one app, with the washi, stickers and pens you made them with."),
    "about": ("about.html", "What snailog is, and why there is a snail."),
    "help": ("help.html", "Answers to the questions people ask about snailog journal."),
    "panduan": ("panduan.html", "Panduan snailog journal: beda bahan dan alat, membuat halaman pertama, dan isi setiap menu."),
    "contact": ("contact.html", "How to reach the people behind snailog."),
    "privacy": ("legal/privacy.html", "What snailog keeps about you, who sees it, and how to delete it."),
    "terms": ("legal/terms.html", "The terms of snailog and the rules of its community."),
    "delete-account": ("delete_account.html", "How to delete your snailog journal account and everything in it."),
    "child-safety": ("child_safety.html", "snailog's standards against child sexual abuse and exploitation."),
}
# The front page until the digital journal and the planner are out (DIGITAL_OUT); then it can go.
BEFORE = ("home_before.html", "Keep your journal pages, stickers, washi and tools in one place, and go live while you make something.")
# Their pictures stay home until then, too.
SOON = ("canvas", "page-*", "paper", "planner-*")

urlpatterns = [path("privacy/", lambda _: None, name="privacy"), path("terms/", lambda _: None, name="terms")]


def tidy(html: str) -> str:
    """As the commit hooks want it: nothing at the end of a line, one newline at the end."""
    return "\n".join(line.rstrip() for line in html.splitlines()).strip() + "\n"


def main() -> None:
    sys.path.insert(0, str(BACKEND))
    settings.configure(
        ROOT_URLCONF=__name__,
        TEMPLATES=[
            {
                "BACKEND": "django.template.backends.django.DjangoTemplates",
                # First ours: its legal/base.html dresses the backend's legal pages.
                "DIRS": [HERE / "templates", BACKEND / "templates"],
            }
        ],
    )
    django.setup()
    from django.utils.formats import date_format

    from apps.core.legal import UPDATED, tells_of

    base = {
        "site": SITE,
        "support_email": EMAIL,
        "operator": OPERATOR,
        "play_url": PLAY_URL,
        "pro_on_sale": True,  # what the privacy page and the terms say about it
        "updated": date_format(UPDATED, "j F Y"),
        "year": UPDATED.year,
    }
    # `make site-soon` to look at it before.
    all_of_it = {"digital": True, "video": True} if os.environ.get("DIGITAL") == "1" else {}
    told = {page: {**tells_of(page), **all_of_it} for page in PAGES}
    pages = dict(PAGES)
    if not told[""]["digital"]:
        pages[""] = BEFORE
    shutil.rmtree(OUT, ignore_errors=True)
    soon = [] if told[""]["digital"] else [f"{name}.webp" for name in SOON]
    shutil.copytree(HERE / "static", OUT, ignore=shutil.ignore_patterns(*soon))
    render = engines["django"].get_template
    for address, (template, description) in pages.items():
        where = f"/{address}/" if address else "/"
        html = render(template).render({**base, **told[address], "path": where, "description": description})
        file = OUT / address / "index.html"
        file.parent.mkdir(exist_ok=True)
        file.write_text(tidy(html))
    (OUT / "404.html").write_text(tidy(render("404.html").render({**base, **told[""], "path": "", "description": ""})))
    (OUT / "robots.txt").write_text(f"User-agent: *\nAllow: /\nSitemap: {SITE}/sitemap.xml\n")
    urls = "".join(f"<url><loc>{SITE}/{a}{'/' if a else ''}</loc></url>" for a in pages)
    (OUT / "sitemap.xml").write_text(
        f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">{urls}</urlset>\n'
    )
    print(f"✓ {len(pages)} pages in {OUT}")


if __name__ == "__main__":
    main()
