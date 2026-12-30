"""Videos of someone's journaling, kept for them (docs/video.md). They come from the phone
straight to the storage, and only their maker gets them back.

Adding to it comes with PRO + Recording, like whole recordings of sound (`apps.sound.cloud`). Once
that's over nothing is lost: what's here can still be watched, downloaded and thrown away."""

import uuid
from typing import Any

from django.core import signing
from django.core.files.storage import default_storage
from django.db import IntegrityError, transaction
from django.db.models import Sum
from django.http import HttpRequest
from rest_framework.exceptions import ValidationError

from apps.core import uploads
from apps.pro import plans
from apps.sound.cloud import CloudFull, SoundPlanNeeded
from apps.users.models import User
from apps.video.models import KeptVideo

CONTENT_TYPE = "video/mp4"
MOST_MS = plans.VIDEO_HOURS * 60 * 60 * 1000
MOST_BYTES_A_MS = 300  # 2.4 Mbps, about twice what the app records at its fullest
_TOKEN = "video.kept.token"  # noqa: S105 (a salt)


def used_ms(owner: User) -> int:
    return KeptVideo.objects.filter(owner=owner).aggregate(all=Sum("ms"))["all"] or 0


def _allow(owner: User, ms: int) -> None:
    if not plans.keeps_sound(owner):
        raise SoundPlanNeeded
    if used_ms(owner) + ms > MOST_MS:
        raise CloudFull("There's no more room for your videos.")


def start(
    owner: User, key: uuid.UUID, size: int, ms: int, request: HttpRequest | None = None
) -> dict[str, Any]:
    """Where to put it; null when it's here already."""
    if KeptVideo.objects.filter(owner=owner, pk=key).exists():
        return {"url": None, "token": None}
    if size > ms * MOST_BYTES_A_MS + 4 * 1024 * 1024:
        raise ValidationError({"size": ["Too much for how long it is."]})
    _allow(owner, ms)
    incoming = f"incoming/{uuid.uuid4().hex}.mp4"
    token = signing.dumps(
        {"o": str(owner.pk), "k": key.hex, "f": incoming, "s": size, "ms": ms}, salt=_TOKEN
    )
    return {"url": uploads.address(incoming, size, request, CONTENT_TYPE), "token": token}


def claim(owner: User, token: str, **about: Any) -> None:
    refused = ValidationError({"token": ["This upload can't be used. Send it again."]})
    try:
        data = signing.loads(token, salt=_TOKEN, max_age=uploads.TOKEN_SECONDS)
    except signing.BadSignature as error:
        raise refused from error
    if data["o"] != str(owner.pk):
        raise refused
    key = uuid.UUID(data["k"])
    try:
        with transaction.atomic():
            # One at a time, or several at once would each be the one that still fits.
            User.objects.select_for_update(no_key=True).get(pk=owner.pk)
            if KeptVideo.objects.filter(owner=owner, pk=key).exists():
                return  # the answer didn't arrive the last time
            _allow(owner, data["ms"])
            try:
                start_of_it, size = uploads.head(data["f"])
            except ValidationError as error:
                raise refused from error
            if size != data["s"] or start_of_it[4:8] != b"ftyp":
                raise refused
            file = uploads.move(data["f"], f"video/kept/{uuid.uuid7().hex}.mp4")
            try:
                KeptVideo.objects.create(
                    pk=key, owner=owner, file=file, size=size, ms=data["ms"], **about
                )
            except BaseException:
                default_storage.delete(file)
                raise
    except IntegrityError as error:  # someone else's
        raise refused from error


@transaction.atomic
def remove(owner: User, take: uuid.UUID) -> None:
    """Out of the cloud. The files go with the rows (`signals`)."""
    for one in KeptVideo.objects.filter(owner=owner, take=take):
        one.delete()
