"""Starting, updating, finishing and cancelling live sessions."""

from typing import Any

from django.core.files.storage import default_storage
from django.db import IntegrityError, transaction
from django.utils import timezone
from PIL import Image
from rest_framework.exceptions import ValidationError

from apps.collection import services as collection
from apps.collection.models import Item
from apps.core.images import process_photo
from apps.live.models import LiveSession, LiveUpdate
from apps.users.models import User


@transaction.atomic
def start(owner: User, *, name: str, **fields: Any) -> LiveSession:
    """A draft creation and its session. One live session per person at a time."""
    if LiveSession.objects.filter(owner=owner, ended_at__isnull=True).exists():
        raise ValidationError("You're already live. Finish or cancel that session first.")
    creation = collection.create_item(
        owner, kind=Item.Kind.CREATION, name=name, draft=True, **fields
    )
    try:
        with transaction.atomic():
            return LiveSession.objects.create(owner=owner, creation=creation)
    except IntegrityError as error:  # a concurrent start won the race
        raise ValidationError("You're already live.") from error


def _require_live(session: LiveSession) -> None:
    if not session.is_live:
        raise ValidationError("This session has ended.")


def set_status(session: LiveSession, status: str) -> LiveSession:
    _require_live(session)
    session.status = status
    session.save(update_fields=["status", "updated_at"])
    return session


@transaction.atomic
def add_update(session: LiveSession, *, note: str = "", image: Any = None) -> LiveUpdate:
    """A timeline entry: a note, a photo (no metadata), or both."""
    _require_live(session)
    if not note and image is None:
        raise ValidationError("Add a photo or a note.")
    update = LiveUpdate(session=session, note=note)
    if image is not None:
        try:
            processed = process_photo(image)
        except (OSError, ValueError, Image.DecompressionBombError) as error:
            raise ValidationError({"image": ["This file isn't a photo we can read."]}) from error
        name = f"{update.id.hex}.jpg"
        update.image.save(name, processed.full, save=False)
        update.thumbnail.save(name.replace(".jpg", "_thumb.jpg"), processed.thumbnail, save=False)
        update.aspect_ratio = processed.aspect_ratio
    update.save()
    session.save(update_fields=["updated_at"])
    return update


@transaction.atomic
def finish(session: LiveSession, actor: User) -> LiveSession:
    """Publish the creation. Without photos of its own, the last timeline photo
    becomes its cover."""
    _require_live(session)
    session.ended_at, session.finished = timezone.now(), True
    session.save(update_fields=["ended_at", "finished", "updated_at"])
    creation = session.creation
    last_photo = session.updates.exclude(image="").order_by("-created_at").first()
    if last_photo is not None and not creation.photos.exists():
        with default_storage.open(last_photo.image.name or "", "rb") as file:
            collection.add_photo(creation, actor, image=file, caption=last_photo.note)
    collection.publish(creation, actor, occurred_at=session.ended_at)
    return session


def cancel(session: LiveSession) -> LiveSession:
    """End without publishing: the creation stays a draft (Me → Drafts)."""
    _require_live(session)
    session.ended_at = timezone.now()
    session.save(update_fields=["ended_at", "updated_at"])
    return session


def erase_owner_live(owner: User) -> None:
    """Timeline photo files of the owner's sessions go once the transaction commits
    (the rows go with the account)."""
    names = [
        name
        for pair in LiveUpdate.objects.filter(session__owner=owner).values_list(
            "image", "thumbnail"
        )
        for name in pair
        if name
    ]

    def delete_files() -> None:
        for name in names:
            default_storage.delete(name)

    transaction.on_commit(delete_files)
