"""A recording that goes from one phone to another of the same person: straight to the storage
(`apps.core.uploads`), and from there to the other phone, which says once it has it."""

import datetime as dt
import uuid
from typing import Any

from django.core import signing
from django.core.files.storage import default_storage
from django.db import IntegrityError, transaction
from django.db.models import Sum
from django.http import HttpRequest
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from apps.core import uploads
from apps.core.media import forget_files
from apps.sound import room
from apps.sound.models import Handover
from apps.users.models import User

CONTENT_TYPE = "audio/mp4"
MAX_BYTES = 300 * 1024 * 1024  # a whole day, as the app records
MOST_WAITING = 1024 * 1024 * 1024  # bytes of one person
WAITS = dt.timedelta(days=30)  # to be fetched
REMEMBERED = dt.timedelta(days=60)
_TOKEN = "sound.handover.token"  # noqa: S105 (a salt)


def start(
    owner: User, key: uuid.UUID, size: int, request: HttpRequest | None = None
) -> dict[str, Any]:
    """Where to put it; null when it's here already."""
    if Handover.objects.filter(owner=owner, pk=key).exists():
        return {"url": None, "token": None}
    waiting = Handover.objects.filter(owner=owner, taken_at=None).aggregate(all=Sum("size"))["all"]
    if (waiting or 0) + size > MOST_WAITING:
        raise ValidationError({"size": ["Too much is waiting already."]})
    incoming = f"incoming/{uuid.uuid4().hex}.m4a"
    token = signing.dumps({"o": str(owner.pk), "k": key.hex, "f": incoming, "s": size}, salt=_TOKEN)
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
    if Handover.objects.filter(owner=owner, pk=key).exists():
        return  # the answer didn't arrive the last time
    try:
        start_of_it, size = uploads.head(data["f"])
    except ValidationError as error:
        raise refused from error
    if size != data["s"] or start_of_it[4:8] != b"ftyp":
        raise refused
    file = uploads.move(data["f"], f"sound/passing/{uuid.uuid7().hex}.m4a")
    try:
        with transaction.atomic():
            made = Handover.objects.create(pk=key, owner=owner, file=file, size=size, **about)
    except IntegrityError as error:  # someone else's, or twice in the same instant
        default_storage.delete(file)
        if not Handover.objects.filter(owner=owner, pk=key).exists():
            raise refused from error
        return
    except BaseException:
        default_storage.delete(file)
        raise
    transaction.on_commit(
        lambda: room.tell(owner.pk, {"type": "handed", "room": str(made.room)}), robust=True
    )


def taken(owner: User, key: uuid.UUID) -> None:
    """The other phone has it: nothing of it stays here."""
    with transaction.atomic():
        found = Handover.objects.select_for_update().filter(owner=owner, pk=key).first()
        if found is None or found.taken_at:
            return
        forget_files([found.file.name])
        found.file, found.levels, found.taken_at = "", b"", timezone.now()
        found.save(update_fields=["file", "levels", "taken_at"])
        about = {"type": "taken", "id": str(found.pk)}
        transaction.on_commit(lambda: room.tell(owner.pk, about), robust=True)


def forget() -> int:
    """Those nobody came for: the phone that recorded them still has them."""
    now = timezone.now()
    with transaction.atomic():
        stale = Handover.objects.filter(taken_at=None, created_at__lt=now - WAITS)
        forget_files(stale.values_list("file", flat=True))
        gone = stale.delete()[0]
        gone += Handover.objects.filter(created_at__lt=now - REMEMBERED).delete()[0]
    return gone


def erase_owner_sound(user: User) -> None:
    """The rows go with the user, the files don't by themselves."""
    forget_files(Handover.objects.filter(owner=user).values_list("file", flat=True))
