"""
Private user uploads: random file names, never served publicly.

Files are reached only through signed, expiring URLs that `signed_url` makes and
`protected_media` answers:
- local disk (development): the view serves the file;
- object storage (S3/R2, `MEDIA_S3_BUCKET` set): the view redirects to a URL the storage
  presigns right then, so the file still comes straight from the bucket.

A signature is valid until the end of the next window (`SIGNED_URL_WINDOW`) and holds
nothing else that changes: the URL is identical all that time, so clients can cache
images by URL, yet a leaked URL stops working. (A storage's own presigned URL embeds the
signing time and changes every second, which is why it is never handed out directly.)
"""

import mimetypes
import time
from typing import Any

from django.conf import settings
from django.core import signing
from django.core.files.storage import default_storage
from django.db.models.fields.files import FieldFile
from django.http import FileResponse, Http404, HttpRequest, HttpResponseRedirect
from django.urls import reverse
from django.views.decorators.http import require_GET

SIGNED_URL_WINDOW = 6 * 60 * 60  # seconds
_SALT = "core.media"


def signed_url(file: FieldFile | None, request: HttpRequest | None = None) -> str | None:
    if not file:
        return None
    window_end = (int(time.time()) // SIGNED_URL_WINDOW + 2) * SIGNED_URL_WINDOW
    # A plain Signer: `signing.dumps` would add the signing time and change the URL.
    token = _signer().sign_object({"p": file.name, "e": window_end}, compress=True)
    url = reverse("protected_media", args=[token])
    return request.build_absolute_uri(url) if request else url


def _signer() -> signing.Signer:
    return signing.Signer(salt=_SALT)


@require_GET
def protected_media(request: HttpRequest, token: str) -> FileResponse | HttpResponseRedirect:
    try:
        data: dict[str, Any] = _signer().unsign_object(token)
    except signing.BadSignature as error:
        raise Http404 from error
    remaining = int(data["e"]) - int(time.time())
    if remaining <= 0:
        raise Http404
    if settings.MEDIA_SIGNED_BY_STORAGE:  # the bucket answers 404 itself for a missing file
        response: FileResponse | HttpResponseRedirect = HttpResponseRedirect(
            default_storage.url(data["p"])
        )
        response["Cache-Control"] = "private, no-store"  # the presigned target expires
        return response
    if not default_storage.exists(data["p"]):
        raise Http404
    content_type = mimetypes.guess_type(data["p"])[0] or "application/octet-stream"
    response = FileResponse(default_storage.open(data["p"], "rb"), content_type=content_type)
    response["Cache-Control"] = f"private, max-age={remaining}"
    return response
