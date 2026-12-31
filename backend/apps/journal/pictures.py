"""The pictures of a journal: from the phone straight to the storage (`apps.core.uploads`).

They're smaller and of more kinds than the photos of a creation: a sticker is a PNG you can
see through, and none of them has a thumbnail. A picture never changes under its name.
"""

import struct
import uuid
from collections.abc import Sequence
from dataclasses import dataclass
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


@dataclass(frozen=True)
class _Sent:
    """One that's in `incoming/`, going by its token."""

    name: str
    file: str
    size: int
    kind: str


def claim(owner: User, tokens: Sequence[str]) -> None:
    """They're here, says the app. Those that are right are kept, also when another isn't."""
    sent = {one.name: one for one in (_read(owner, token) for token in tokens)}
    mine = Picture.objects.filter(owner=owner, removed_at=None)
    # The answer didn't arrive the last time.
    here = set(mine.filter(key__in=sent).values_list("key", flat=True))
    new = [one for one in sent.values() if one.name not in here]
    if new and not has_room(Picture, owner):
        raise ValidationError({"pictures": ["Too many."]})
    tried = uploads.in_storage(_moved, new)
    found = [(one, *it) for one, it in zip(new, tried, strict=True) if isinstance(it, tuple)]
    if found:
        try:
            _keep(owner, found)
        except BaseException:
            uploads.in_storage(default_storage.delete, [file for _, file, _ in found])
            raise
    if wrong := next((it for it in tried if isinstance(it, Exception)), None):
        raise wrong


def _read(owner: User, token: str) -> _Sent:
    refused = ValidationError({"pictures": ["This upload can't be used. Send it again."]})
    try:
        data = signing.loads(token, salt=_TOKEN, max_age=uploads.TOKEN_SECONDS)
    except signing.BadSignature as error:
        raise refused from error
    if data["o"] != str(owner.pk):
        raise refused
    return _Sent(data["n"], data["f"], data["s"], data["t"])


def _moved(one: _Sent) -> tuple[str, tuple[int, int]] | Exception:
    """Where it is from now on, and how large it is."""
    try:
        start_of_it, size = uploads.head(one.file)
        shape = (png_shape if one.kind == PNG else uploads.jpeg_shape)(start_of_it)
        if size != one.size or shape is None or max(shape) > LONGEST:
            return ValidationError({"pictures": ["This isn't a picture we can keep."]})
        ending = ENDINGS[one.kind]
        return uploads.move(one.file, f"journal/{uuid.uuid7().hex}.{ending}"), shape
    except Exception as error:
        return error


def _keep(owner: User, found: Sequence[tuple[_Sent, str, tuple[int, int]]]) -> None:
    with writing(owner) as turn:
        for one, file, (width, height) in found:
            Picture.objects.update_or_create(  # it can have been here before
                owner=owner,
                key=one.name,
                defaults={
                    "revision": turn.next(),
                    "removed_at": None,
                    "file": file,
                    "content_type": one.kind,
                    "size": one.size,
                    "width": width,
                    "height": height,
                },
            )
        for one, *_ in found:
            showing.arrived(owner, one.name, turn.next)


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
