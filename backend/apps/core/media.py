"""
Private user uploads: random file names, never served publicly.

Files are reached only through signed, expiring URLs:
- object storage (S3/R2, `MEDIA_S3_BUCKET` set): the storage presigns its own URLs;
- local disk (development): `signed_url` signs the path and `protected_media` serves it.

A signature is valid until the end of the next window (`SIGNED_URL_WINDOW`), so URLs stay
identical for a while and clients can cache images, yet a leaked URL stops working.
"""

import mimetypes
import time
from typing import Any

from django.conf import settings
from django.core import signing
from django.core.files.storage import default_storage
from django.db.models.fields.files import FieldFile
from django.http import FileResponse, Http404, HttpRequest
from django.urls import reverse
from django.views.decorators.http import require_GET

SIGNED_URL_WINDOW = 6 * 60 * 60  # seconds
_SALT = "core.media"


def signed_url(file: FieldFile | None, request: HttpRequest | None = None) -> str | None:
    if not file:
        return None
    if settings.MEDIA_SIGNED_BY_STORAGE:
        return file.url
    window_end = (int(time.time()) // SIGNED_URL_WINDOW + 2) * SIGNED_URL_WINDOW
    token = signing.dumps({"p": file.name, "e": window_end}, salt=_SALT, compress=True)
    url = reverse("protected_media", args=[token])
    return request.build_absolute_uri(url) if request else url


@require_GET
def protected_media(request: HttpRequest, token: str) -> FileResponse:
    try:
        data: dict[str, Any] = signing.loads(token, salt=_SALT)
    except signing.BadSignature as error:
        raise Http404 from error
    remaining = int(data["e"]) - int(time.time())
    if remaining <= 0 or not default_storage.exists(data["p"]):
        raise Http404
    content_type = mimetypes.guess_type(data["p"])[0] or "application/octet-stream"
    response = FileResponse(default_storage.open(data["p"], "rb"), content_type=content_type)
    response["Cache-Control"] = f"private, max-age={remaining}"
    return response
