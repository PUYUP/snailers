"""Whole recordings of someone, kept for them (docs/sound.md). They come from the phone straight
to the storage, and only their maker gets them back; unless they share the full session.

Adding to it comes with PRO + Recording. Once that's over nothing is lost: what's here can still be
heard, downloaded and thrown away."""

import uuid
from collections.abc import Iterable, Sequence
from typing import Any

from django.core import signing
from django.core.files.storage import default_storage
from django.db import IntegrityError, transaction
from django.db.models import Sum
from django.http import HttpRequest
from rest_framework.exceptions import APIException, NotFound, ValidationError

from apps.core import uploads
from apps.pro import plans
from apps.sound import shares
from apps.sound.handovers import CONTENT_TYPE
from apps.sound.models import Kept, Share
from apps.users.models import User

MOST_MS = plans.SOUND_HOURS * 60 * 60 * 1000
MOST_BYTES_A_MS = 8  # 64 kbps, twice what the app records
_TOKEN = "sound.kept.token"  # noqa: S105 (a salt)


class SoundPlanNeeded(APIException):
    status_code = 402
    default_code = "sound_plan_needed"
    default_detail = "Keeping whole recordings comes with PRO + Recording."


class CloudFull(APIException):
    status_code = 409
    default_code = "cloud_full"
    default_detail = "There's no more room for your recordings."


def used_ms(owner: User) -> int:
    return Kept.objects.filter(owner=owner).aggregate(all=Sum("ms"))["all"] or 0


def _allow(owner: User, ms: int) -> None:
    if not plans.keeps_sound(owner):
        raise SoundPlanNeeded
    if used_ms(owner) + ms > MOST_MS:
        raise CloudFull


def start(
    owner: User, key: uuid.UUID, size: int, ms: int, request: HttpRequest | None = None
) -> dict[str, Any]:
    """Where to put it; null when it's here already."""
    if Kept.objects.filter(owner=owner, pk=key).exists():
        return {"url": None, "token": None}
    if size > ms * MOST_BYTES_A_MS + 1024 * 1024:
        raise ValidationError({"size": ["Too much for how long it is."]})
    _allow(owner, ms)
    incoming = f"incoming/{uuid.uuid4().hex}.m4a"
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
            if Kept.objects.filter(owner=owner, pk=key).exists():
                return  # the answer didn't arrive the last time
            _allow(owner, data["ms"])
            try:
                start_of_it, size = uploads.head(data["f"])
            except ValidationError as error:
                raise refused from error
            if size != data["s"] or start_of_it[4:8] != b"ftyp":
                raise refused
            file = uploads.move(data["f"], f"sound/kept/{uuid.uuid7().hex}.m4a")
            try:
                Kept.objects.create(
                    pk=key, owner=owner, file=file, size=size, ms=data["ms"], **about
                )
            except BaseException:
                default_storage.delete(file)
                raise
    except IntegrityError as error:  # someone else's
        raise refused from error


def remove_piece(owner: User, kind: str, about: str, key: uuid.UUID) -> None:
    """Only this stretch of it. Others who hear the full session hear the rest."""
    with transaction.atomic():
        for one in Kept.objects.filter(owner=owner, kind=kind, about=about, pk=key):
            one.delete()
        share = (
            Share.objects.select_for_update()
            .filter(owner=owner, kind=kind, about=about, heard=Share.Heard.FULL)
            .first()
        )
        if share is None or str(key) not in share.parts:
            return
        share.parts = [part for part in share.parts if part != str(key)]
        left = Kept.objects.filter(owner=owner, pk__in=share.parts).aggregate(all=Sum("ms"))["all"]
        if not left:
            share.delete()
            return
        share.ms = left
        share.save(update_fields=["parts", "ms", "changed_at"])


def remove(owner: User, kind: str, about: str) -> None:
    """Out of the cloud. What's shared of it in full can't be heard any more either. The files
    go with the rows (`signals`)."""
    with transaction.atomic():
        for share in Share.objects.filter(
            owner=owner, kind=kind, about=about, heard=Share.Heard.FULL
        ):
            share.delete()
        for one in Kept.objects.filter(owner=owner, kind=kind, about=about):
            one.delete()


def share_full(owner: User, kind: str, about: str, pieces: Sequence[uuid.UUID]) -> Share:
    """Others hear these from beginning to end, and nothing that's recorded after. 404 while
    others have nothing to see yet that it belongs to: the app tries again later."""
    if not plans.keeps_sound(owner):
        raise SoundPlanNeeded
    with transaction.atomic():
        User.objects.select_for_update(no_key=True).get(pk=owner.pk)
        creation = shares.made_with(owner, kind, about)
        if creation is None:
            raise NotFound("There's nothing to be seen yet that this belongs to.")
        here = Kept.objects.filter(owner=owner, kind=kind, about=about, pk__in=pieces)
        some = list(here.order_by("began", "id").values_list("pk", "ms"))
        if len(some) != len(set(pieces)):
            raise ValidationError({"pieces": ["Not all of them are in the cloud."]})
        return shares.put(
            {"owner": owner, "kind": kind, "about": about},
            creation=creation,
            heard=Share.Heard.FULL,
            file="",
            size=0,
            ms=sum(ms for _, ms in some),
            parts=[str(pk) for pk, _ in some],
            levels=b"",
        )


def of_shares(some: Iterable[Share]) -> dict[int, list[Kept]]:
    """What's to be heard of those that are shared in full, by the share."""
    full = [share for share in some if share.heard == Share.Heard.FULL]
    ids = {pk for share in full for pk in share.parts}
    found = {str(one.pk): one for one in Kept.objects.filter(pk__in=ids)} if ids else {}
    return {share.pk: [found[pk] for pk in share.parts if pk in found] for share in full}
