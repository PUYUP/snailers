"""
Private user uploads: random file names, never served publicly.

Files are reached only through signed, expiring URLs that `signed_url` makes and
`protected_media` answers:
- local disk (development): the view serves the file;
- object storage (S3/R2, `MEDIA_S3_BUCKET` set): the view redirects to a URL the storage
  presigns right then, so the file still comes straight from the bucket.

A signature is valid until the end of the next window (`SIGNED_URL_WINDOW`) and holds
nothing else that changes: the URL is identical all that time, so clients can cache
images by URL, yet a leaked URL stops working. A storage's own presigned URL embeds the
signing time and changes every second.

Pictures that are shown to many (`shown_url`: the feed, comments, faces, live sessions) would
each come by here first, only to be sent on. Their addresses are of the storage itself, signed
as of the start of the window instead of now, so they stay the same just as long.
"""

import datetime as dt
import hashlib
import hmac
import mimetypes
import time
from collections.abc import Iterable, Sequence
from functools import lru_cache
from pathlib import PurePosixPath
from typing import Any
from urllib.parse import parse_qs, quote, urlsplit

from django.conf import settings
from django.core import signing
from django.core.files.storage import default_storage
from django.db import transaction
from django.db.models.fields.files import FieldFile
from django.http import FileResponse, Http404, HttpRequest, HttpResponseRedirect
from django.urls import reverse
from django.views.decorators.http import require_GET

SIGNED_URL_WINDOW = 6 * 60 * 60  # seconds
AT_ONCE = 1000  # files deleted in one request to the storage: that's its limit
_SALT = "core.media"
# In front of the name of a picture that isn't one's own collection's.
SEEN = "+"


def signed_url(
    file: FieldFile | None, request: HttpRequest | None = None, *, named: bool = False
) -> str | None:
    """`named`: with the name of the file behind a `#`. The address changes every few hours,
    that name never, so an app can keep the picture."""
    if not file:
        return None
    url = _path(file.name or "", _window_end())
    if named:
        url += f"#{PurePosixPath(file.name or '').stem}"
    return f"{_origin(request)}{url}" if request else url


def shown_url(file: FieldFile | None, request: HttpRequest | None = None) -> str | None:
    """Of a picture for whoever may see it. Behind the `#` its name, so an app can keep it."""
    if not file:
        return None
    name = file.name or ""
    if settings.MEDIA_SIGNED_BY_STORAGE:
        url: str | None = _straight(name, _window_end())
    else:
        url = signed_url(file, request)
    return f"{url}#{SEEN}{quote(PurePosixPath(name).stem)}"


def _window_end() -> int:
    return (int(time.time()) // SIGNED_URL_WINDOW + 2) * SIGNED_URL_WINDOW


# A clock of the storage that's behind ours doesn't take it for one from the future.
_EARLIER = 5 * 60


@lru_cache(maxsize=16_384)
def _straight(name: str, window_end: int) -> str:
    """Presigned as the storage's own library does it (AWS Signature Version 4), but as of the
    start of the window."""
    base, key_id, region = _storage_base()
    valid = 2 * SIGNED_URL_WINDOW + _EARLIER
    since = dt.datetime.fromtimestamp(window_end - valid, dt.UTC).strftime("%Y%m%dT%H%M%SZ")
    scope = f"{since[:8]}/{region}/s3/aws4_request"
    url = urlsplit(base + quote(name, safe="/~"))
    asked = {
        "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
        "X-Amz-Credential": f"{key_id}/{scope}",
        "X-Amz-Date": since,
        "X-Amz-Expires": str(valid),
        "X-Amz-SignedHeaders": "host",
    }
    query = "&".join(f"{key}={quote(value, safe='-_.~')}" for key, value in asked.items())
    request = f"GET\n{url.path}\n{query}\nhost:{url.netloc}\n\nhost\nUNSIGNED-PAYLOAD"
    what = f"AWS4-HMAC-SHA256\n{since}\n{scope}\n{hashlib.sha256(request.encode()).hexdigest()}"
    signature = hmac.new(_day_key(since[:8], region), what.encode(), hashlib.sha256).hexdigest()
    return f"{url.geturl()}?{query}&X-Amz-Signature={signature}"


@lru_cache(maxsize=1)
def _storage_base() -> tuple[str, str, str]:
    """Where the files are, who we are there and in which region: as the library has it."""
    address, _, query = default_storage.url("x").partition("?")
    key_id, _day, region, *_rest = parse_qs(query)["X-Amz-Credential"][0].rsplit("/", 4)
    return address[:-1], key_id, region


@lru_cache(maxsize=4)
def _day_key(day: str, region: str) -> bytes:
    key = b"AWS4" + default_storage.secret_key.encode()  # type: ignore[attr-defined]
    for part in (day, region, "s3", "aws4_request"):
        key = hmac.new(key, part.encode(), hashlib.sha256).digest()
    return key


@lru_cache(maxsize=16_384)
def _path(name: str, window_end: int) -> str:
    """The same for all who may see it: a cover in the feed is asked for again and again, and
    a copy of someone's collection has thousands."""
    # A plain Signer: `signing.dumps` would add the signing time and change the URL.
    token = _signer().sign_object({"p": name, "e": window_end}, compress=True)
    return reverse("protected_media", args=[token])


def _origin(request: HttpRequest) -> str:
    """Like https://api.snailog.com; worked out once for a request."""
    kept: dict[str, Any] = request.META
    if "snailog.origin" not in kept:
        kept["snailog.origin"] = request.build_absolute_uri("/")[:-1]
    return kept["snailog.origin"]


def forget_files(names: Iterable[str | None]) -> None:
    """Files nothing points to any more go once what's being written is committed; not while
    someone waits for it, as the storage takes its time for each."""
    from apps.core.tasks import delete_files

    if found := sorted({name for name in names if name}):
        transaction.on_commit(lambda: delete_files.delay(found), robust=True)


def delete_files_now(names: Sequence[str]) -> None:
    if not settings.MEDIA_SIGNED_BY_STORAGE:
        for name in names:
            default_storage.delete(name)
        return
    client = default_storage.connection.meta.client  # type: ignore[attr-defined]
    bucket = default_storage.bucket_name  # type: ignore[attr-defined]
    for at in range(0, len(names), AT_ONCE):
        some = [{"Key": name} for name in names[at : at + AT_ONCE]]
        answer = client.delete_objects(Bucket=bucket, Delete={"Objects": some, "Quiet": True})
        if errors := answer.get("Errors"):
            raise RuntimeError(f"{len(errors)} files not deleted: {errors[0]}")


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
