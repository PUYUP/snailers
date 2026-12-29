"""The pictures of a journal: from the phone straight to the storage (`apps.core.uploads`).

They're smaller and of more kinds than the photos of a creation: a sticker is a PNG you can
see through, and none of them has a thumbnail. A picture never changes under its name.
"""

import struct
import uuid
from collections.abc import Sequence
from typing import Any

from django.core import signing
from django.core.files.storage import default_storage
from django.http import HttpRequest
from rest_framework.exceptions import ValidationError

from apps.core import uploads
from apps.core.media import signed_url
from apps.journal import showing
from apps.journal.models import Picture
from apps.journal.services import has_room, writing
from apps.users.models import User

JPEG, PNG = "image/jpeg", "image/png"
ENDINGS = {JPEG: "jpg", PNG: "png"}
MAX_BYTES, LONGEST = 12 * 1024 * 1024, 2600
AT_ONCE = 50
_TOKEN = "journal.pictures.token"  # noqa: S105 (a salt)


def start(
    owner: User, wanted: Sequence[dict[str, Any]], request: HttpRequest | None = None
) -> list[dict[str, Any]]:
    """Where to put each; null for one that's here already."""
    names = [one["name"] for one in wanted]
    mine = Picture.objects.filter(owner=owner, removed_at=None)
    here = set(mine.filter(key__in=names).values_list("key", flat=True))
    answer = []
    for one in wanted:
        name, size, kind = one["name"], one["size"], one["content_type"]
        if name in here:
            answer.append({"name": name, "url": None, "token": None})
            continue
        incoming = f"incoming/{uuid.uuid4().hex}.{ENDINGS[kind]}"
        token = signing.dumps(
            {"o": str(owner.pk), "n": name, "f": incoming, "s": size, "t": kind}, salt=_TOKEN
        )
        url = uploads.address(incoming, size, request, kind)
        answer.append({"name": name, "url": url, "token": token})
    return answer


def claim(owner: User, tokens: Sequence[str]) -> None:
    for token in tokens:
        _claim(owner, token)


def _claim(owner: User, token: str) -> None:
    refused = ValidationError({"pictures": ["This upload can't be used. Send it again."]})
    try:
        data = signing.loads(token, salt=_TOKEN, max_age=uploads.TOKEN_SECONDS)
    except signing.BadSignature as error:
        raise refused from error
    if data["o"] != str(owner.pk):
        raise refused
    mine = Picture.objects.filter(owner=owner)
    if mine.filter(
        key=data["n"], removed_at=None
    ).exists():  # the answer didn't arrive the last time
        return
    start_of_it, size = uploads.head(data["f"])
    shape = (png_shape if data["t"] == PNG else uploads.jpeg_shape)(start_of_it)
    if size != data["s"] or shape is None or max(shape) > LONGEST:
        raise ValidationError({"pictures": ["This isn't a picture we can keep."]})
    if not has_room(Picture, owner):
        raise ValidationError({"pictures": ["Too many."]})
    ending = ENDINGS[data["t"]]
    file = uploads.move(data["f"], f"journal/{uuid.uuid7().hex}.{ending}")
    try:
        with writing(owner) as turn:
            Picture.objects.update_or_create(  # it can have been here before
                owner=owner,
                key=data["n"],
                defaults={
                    "revision": turn.next(),
                    "removed_at": None,
                    "file": file,
                    "content_type": data["t"],
                    "size": size,
                    "width": shape[0],
                    "height": shape[1],
                },
            )
            showing.arrived(owner, data["n"], turn.next)
    except BaseException:
        default_storage.delete(file)
        raise


def addresses(
    owner: User, names: Sequence[str], request: HttpRequest | None = None
) -> list[dict[str, Any]]:
    """Where to get them; those that aren't here are left out."""
    return [
        {"name": one.key, "url": signed_url(one.file, request), "size": one.size}
        for one in Picture.objects.filter(owner=owner, key__in=names, removed_at=None)
    ]


def png_shape(head: bytes) -> tuple[int, int] | None:
    """(width, height) of a PNG going by its first bytes; None if it isn't one, or if it says
    more than the picture itself (where it was taken, with what)."""
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    at = 8
    while at + 8 <= len(head):
        (length,), kind = struct.unpack(">I", head[at : at + 4]), head[at + 4 : at + 8]
        if kind in (b"eXIf", b"tEXt", b"zTXt", b"iTXt"):
            return None
        if kind == b"IDAT":
            width, height = struct.unpack(">II", head[16:24])
            return (width, height) if width and height else None
        at += 12 + length
    return None
