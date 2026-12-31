"""Photos on their way in: from the phone straight to the storage, never through the API.

    1. `start`   the app says how big its photo and thumbnail are; it gets an address for
                 each, good for a quarter of an hour, and a token.
    2.           it PUTs both there (production: the bucket itself; local disk: `receive`).
    3. `claimed` with the token the app says what the photos are for. The storage copies
                 them from `incoming/` to where they stay, and they're ours.

The app makes the photo upright, small enough and free of metadata (phone photos carry
their GPS location) before it leaves the phone. Only the first bytes are read here, to
see that it did. What's never claimed stays in `incoming/`: let the bucket delete that
after a day (docs/deployment.md).

An address only takes the exact size and type it was made for. It keeps working for a
while after the claim, which is why the photo moves: nobody can swap it afterwards.
"""

import secrets
import struct
import uuid
from collections.abc import Callable, Iterable, Iterator, Sequence
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Any

from botocore.exceptions import ClientError
from django.conf import settings
from django.core import signing
from django.core.files.base import ContentFile
from django.core.files.storage import default_storage
from django.http import HttpRequest, HttpResponse
from django.urls import reverse
from django.utils.translation import gettext as _
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_http_methods
from rest_framework.exceptions import ValidationError

from apps.core.parallel import AT_ONCE, side_by_side
from apps.users.models import User

CONTENT_TYPE = "image/jpeg"
FULL_SIZE, THUMBNAIL_SIZE = 2400, 640  # px, the longest side
MAX_BYTES, MAX_THUMBNAIL_BYTES = 8 * 1024 * 1024, 1024 * 1024
ADDRESS_SECONDS, TOKEN_SECONDS = 15 * 60, 24 * 60 * 60
HEAD_BYTES = 64 * 1024
_TOKEN, _ADDRESS = "core.uploads.token", "core.uploads.address"


@dataclass(frozen=True)
class StoredPhoto:
    """Names in the storage of a photo that's there to stay."""

    image: str
    thumbnail: str
    aspect_ratio: float  # width / height
    caption: str = ""


# ----------------------------------------------------------------------------- start ----


def start(
    owner: User, *, size: int, thumbnail_size: int, request: HttpRequest | None = None
) -> dict[str, str]:
    key = secrets.token_hex(16)
    photo, thumbnail = _incoming(key)
    return {
        "photo": signing.dumps(
            {"o": str(owner.pk), "k": key, "s": [size, thumbnail_size]}, salt=_TOKEN
        ),
        "photo_url": address(photo, size, request),
        "thumbnail_url": address(thumbnail, thumbnail_size, request),
    }


def _incoming(key: str) -> tuple[str, str]:
    return f"incoming/{key}.jpg", f"incoming/{key}_thumb.jpg"


def _bucket() -> tuple[Any, str]:
    return default_storage.connection.meta.client, default_storage.bucket_name  # type: ignore[attr-defined]


def address(
    name: str,
    size: int,
    request: HttpRequest | None = None,
    content_type: str = CONTENT_TYPE,
) -> str:
    if settings.MEDIA_SIGNED_BY_STORAGE:
        client, bucket = _bucket()
        return client.generate_presigned_url(
            "put_object",
            Params={
                "Bucket": bucket,
                "Key": name,
                "ContentType": content_type,
                "ContentLength": size,
            },
            ExpiresIn=ADDRESS_SECONDS,
        )
    token = signing.dumps({"n": name, "s": size, "t": content_type}, salt=_ADDRESS)
    url = reverse("receive_upload", args=[token])
    return request.build_absolute_uri(url) if request else url


@csrf_exempt
@require_http_methods(["PUT"])
def receive(request: HttpRequest, token: str) -> HttpResponse:
    """The bucket's part, for development without one."""
    try:
        data = signing.loads(token, salt=_ADDRESS, max_age=ADDRESS_SECONDS)
    except signing.BadSignature:
        return HttpResponse(status=403)
    length = request.headers.get("Content-Length") or ""
    if (
        settings.MEDIA_SIGNED_BY_STORAGE
        or length != str(data["s"])
        or request.content_type != data.get("t", CONTENT_TYPE)
    ):
        return HttpResponse(status=403)
    default_storage.delete(data["n"])
    default_storage.save(data["n"], ContentFile(request.read(data["s"])))
    return HttpResponse(status=200)


# ----------------------------------------------------------------------------- claim ----


def in_storage[T, R](do: Callable[[T], R], things: Iterable[T]) -> list[R]:
    """Several things for the storage to do, next to each other: a bucket is far away and
    takes its time for each."""
    return side_by_side(do, things, at_once=AT_ONCE if settings.MEDIA_SIGNED_BY_STORAGE else 1)


@contextmanager
def claimed(owner: User, token: str, folder: str, *, square: bool = False) -> Iterator[StoredPhoto]:
    """The photo, moved into `folder`. If what's done with it fails, it's deleted again."""
    with claimed_together(owner, [token], folder, square=square) as (stored,):
        yield stored


@contextmanager
def claimed_together(
    owner: User, tokens: Sequence[str], folder: str, *, square: bool = False
) -> Iterator[list[StoredPhoto]]:
    """The same with several: all of them, or none."""

    def claim(token: str) -> StoredPhoto | Exception:
        try:
            return _claim(owner, token, folder, square=square)
        except Exception as error:
            return error

    claims = in_storage(claim, tokens)
    stored = [one for one in claims if isinstance(one, StoredPhoto)]
    try:
        for one in claims:
            if isinstance(one, Exception):
                raise one
        yield stored
    except BaseException:
        files = [name for one in stored for name in (one.image, one.thumbnail)]
        in_storage(default_storage.delete, files)
        raise


def _refuse(message: str) -> ValidationError:
    return ValidationError({"photo": [message]})


def _claim(owner: User, token: str, folder: str, *, square: bool) -> StoredPhoto:
    try:
        data = signing.loads(token, salt=_TOKEN, max_age=TOKEN_SECONDS)
    except signing.BadSignature as error:
        raise _refuse(_("This upload has expired. Add the photo again.")) from error
    if data["o"] != str(owner.pk):
        raise _refuse(_("This upload has expired. Add the photo again."))
    incoming = _incoming(data["k"])
    shapes = in_storage(
        lambda it: _checked(*it),
        zip(incoming, data["s"], (FULL_SIZE, THUMBNAIL_SIZE), strict=True),
    )
    if square and abs(shapes[0] - 1) > 0.02:
        raise _refuse(_("This photo has to be a square."))
    if abs(shapes[0] / shapes[1] - 1) > 0.05:
        raise _refuse(_("This photo and its thumbnail don't have the same shape."))
    name = uuid.uuid7().hex
    image, thumbnail = in_storage(
        lambda it: move(*it),
        zip(incoming, (f"{folder}/{name}.jpg", f"{folder}/{name}_thumb.jpg"), strict=True),
    )
    return StoredPhoto(image, thumbnail, shapes[0])


def _checked(name: str, size: int, longest: int) -> float:
    """Width / height, once it's sure this is the photo that was announced."""
    start_of_it, there = head(name)
    shape = jpeg_shape(start_of_it)
    if there != size or shape is None:
        raise _refuse(_("This file isn't a photo we can read."))
    width, height = shape
    if max(shape) > longest:
        raise _refuse(_("Photos can be up to %(longest)s pixels.") % {"longest": longest})
    return width / height


def head(name: str) -> tuple[bytes, int]:
    """The first bytes of a file, and how many it has in all."""
    missing = _refuse(_("The photo didn't arrive. Try again."))
    if settings.MEDIA_SIGNED_BY_STORAGE:
        client, bucket = _bucket()
        try:
            answer = client.get_object(Bucket=bucket, Key=name, Range=f"bytes=0-{HEAD_BYTES - 1}")
        except ClientError as error:
            if error.response["Error"]["Code"] in ("NoSuchKey", "404"):
                raise missing from error
            raise
        return answer["Body"].read(), int(answer["ContentRange"].rpartition("/")[2])
    if not default_storage.exists(name):
        raise missing
    with default_storage.open(name) as file:
        return file.read(HEAD_BYTES), default_storage.size(name)


def move(old: str, new: str) -> str:
    if settings.MEDIA_SIGNED_BY_STORAGE:  # inside the bucket: nothing passes through here
        client, bucket = _bucket()
        client.copy_object(Bucket=bucket, Key=new, CopySource={"Bucket": bucket, "Key": old})
        client.delete_object(Bucket=bucket, Key=old)
        return new
    with default_storage.open(old) as file:
        new = default_storage.save(new, ContentFile(file.read()))
    default_storage.delete(old)
    return new


def jpeg_shape(head: bytes) -> tuple[int, int] | None:
    """(width, height) of a JPEG going by its first bytes; None if it isn't one, or if it
    says more than the picture itself (EXIF, XMP, IPTC, comments)."""
    if head[:2] != b"\xff\xd8":
        return None
    at = 2
    while at + 9 <= len(head):
        if head[at] != 0xFF:
            return None
        marker = head[at + 1]
        if marker == 0xFF:  # padding
            at += 1
            continue
        if marker in (0xE1, 0xED, 0xFE):
            return None
        if marker in (0xC0, 0xC1, 0xC2):
            height, width = struct.unpack(">HH", head[at + 5 : at + 9])
            return (width, height) if width and height else None
        if marker == 0xDA:  # the picture starts and never said how big it is
            return None
        at += 2 + struct.unpack(">H", head[at + 2 : at + 4])[0]
    return None
