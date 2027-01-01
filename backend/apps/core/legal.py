"""What anyone can read without the app: privacy, and the terms with the community rules.
The app stores ask for both addresses; `/privacy/#delete` tells how to delete an account."""

import datetime as dt

from django.conf import settings
from django.http import HttpRequest, HttpResponse
from django.shortcuts import render
from django.utils.formats import date_format

# Change it together with the words in templates/legal/.
UPDATED = dt.date(2026, 12, 26)
# Whether the app in the store has the digital journal (1.3.0). Turn it on when that version is
# out: privacy, and on snailog.com the front page, help and guide then tell about it too. Set
# `UPDATED` to that day.
DIGITAL_OUT = False
# Whether that version can record a video of a live session, too: known once it's been tried out.
VIDEO_OUT = False


def _page(request: HttpRequest, name: str) -> HttpResponse:
    return render(
        request,
        f"legal/{name}.html",
        {
            "updated": date_format(UPDATED, "j F Y"),
            "operator": settings.LEGAL_OPERATOR,
            "support_email": settings.SUPPORT_EMAIL,
            "pro_on_sale": settings.PRO_ON_SALE,
            "digital": DIGITAL_OUT,
            "video": DIGITAL_OUT and VIDEO_OUT,
        },
    )


def privacy(request: HttpRequest) -> HttpResponse:
    return _page(request, "privacy")


def terms(request: HttpRequest) -> HttpResponse:
    return _page(request, "terms")
