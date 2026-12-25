"""Starting, updating, finishing and cancelling live sessions."""

import datetime as dt
import uuid
from typing import Any

from django.core.files.storage import default_storage
from django.db import IntegrityError, transaction
from django.utils import timezone
from PIL import Image
from rest_framework.exceptions import NotFound, ValidationError

from apps.activity import services as activity
from apps.activity.models import Activity
from apps.collection import services as collection
from apps.collection.models import Item
from apps.core.images import process_photo
from apps.feed.models import Sticker
from apps.live import realtime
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
            session = LiveSession.objects.create(owner=owner, creation=creation)
    except IntegrityError as error:  # a concurrent start won the race
        raise ValidationError("You're already live.") from error
    activity.record(
        owner,
        Activity.Type.WENT_LIVE,
        creation,
        live_session=session,
        occurred_at=session.started_at,
    )
    return session


def _lock_live(session: LiveSession) -> LiveSession:
    """The session's row, re-read and locked until the transaction ends, so two
    requests (a double-tapped Finish, a Finish and a Cancel) can't both pass."""
    locked = LiveSession.objects.select_for_update().get(pk=session.pk)
    if not locked.is_live:
        raise ValidationError("This session has ended.")
    return locked


def _delete_files(names: list[str]) -> None:
    for name in names:
        if name:
            default_storage.delete(name)


@transaction.atomic
def set_status(session: LiveSession, status: str) -> LiveSession:
    session = _lock_live(session)
    session.status = status
    session.save(update_fields=["status", "updated_at"])
    realtime.announce(session.pk)
    return session


def add_update(
    session: LiveSession,
    *,
    note: str = "",
    image: Any = None,
    client_id: uuid.UUID | None = None,
    taken_at: dt.datetime | None = None,
) -> LiveUpdate:
    """A timeline entry: a note, a photo (no metadata), or both. The photo is processed
    and stored before the session is locked; if the entry then doesn't make it into the
    database, its files are removed again. Sent again with the same `client_id`, it's
    the one that's already there."""
    if not note and image is None:
        raise ValidationError("Add a photo or a note.")
    if client_id is not None:
        if sent := LiveUpdate.objects.filter(pk=client_id).first():
            return _same_session(sent, session)
        update = LiveUpdate(id=client_id, note=note)
    else:
        update = LiveUpdate(note=note)
    if taken_at is not None:
        update.created_at = min(max(taken_at, session.started_at), timezone.now())
    written: list[str] = []
    try:
        if image is not None:
            try:
                processed = process_photo(image)
            except (OSError, ValueError, Image.DecompressionBombError) as error:
                raise ValidationError(
                    {"image": ["This file isn't a photo we can read."]}
                ) from error
            name = f"{update.id.hex}.jpg"
            update.image.save(name, processed.full, save=False)
            written.append(update.image.name or "")
            thumb = name.replace(".jpg", "_thumb.jpg")
            update.thumbnail.save(thumb, processed.thumbnail, save=False)
            written.append(update.thumbnail.name or "")
            update.aspect_ratio = processed.aspect_ratio
        with transaction.atomic():
            update.session = _lock_live(session)
            update.save(force_insert=True)
            update.session.save(update_fields=["updated_at"])
            realtime.announce(update.session.pk)
    except IntegrityError:  # the same one arrived twice at once
        _delete_files(written)
        return _same_session(LiveUpdate.objects.get(pk=update.pk), session)
    except BaseException:
        _delete_files(written)
        raise
    return update


def _same_session(update: LiveUpdate, session: LiveSession) -> LiveUpdate:
    if update.session_id != session.pk:
        raise ValidationError("This moment belongs to another session.")
    return update


@transaction.atomic
def finish(session: LiveSession, actor: User) -> LiveSession:
    """Publish the creation with every timeline photo. Without photos of its own, the
    last one becomes its cover."""
    session = _lock_live(session)
    session.ended_at, session.finished = timezone.now(), True
    session.save(update_fields=["ended_at", "finished", "updated_at"])
    creation = session.creation
    collection.attach_photos(creation, actor, _photos_for(session))
    collection.publish(creation, actor, occurred_at=session.ended_at, announce=False)
    realtime.announce(session.pk, "ended")
    activity.record(
        actor,
        Activity.Type.FINISHED_LIVE,
        creation,
        live_session=session,
        occurred_at=session.ended_at,
    )
    return session


def _photos_for(session: LiveSession) -> list[collection.StoredPhoto]:
    """The session's photos: the last one first, as it shows the result, then how it got
    there from the start."""
    updates = list(session.updates.exclude(image="").order_by("created_at"))
    return [
        collection.StoredPhoto(
            image=update.image.name or "",
            thumbnail=update.thumbnail.name or "",
            aspect_ratio=update.aspect_ratio,
            caption=update.note,
        )
        for update in updates[-1:] + updates[:-1]
    ]


@transaction.atomic
def cancel(session: LiveSession) -> LiveSession:
    """End without publishing: the creation stays a draft (Me → Drafts)."""
    session = _lock_live(session)
    session.ended_at = timezone.now()
    session.save(update_fields=["ended_at", "updated_at"])
    realtime.announce(session.pk, "ended")
    return session


def stick(session: LiveSession, user: User, kind: str) -> None:
    """A sticker flying over the stage for everyone watching, as often as they like; the
    first of its kind also stays on the creation. The maker is there: no notification."""
    if not session.is_live:
        raise ValidationError("This session has ended.")
    if session.owner_id == user.pk:
        raise ValidationError("Stickers come from the people watching.")
    Sticker.objects.get_or_create(user=user, item=session.creation, kind=kind)
    realtime.send(session.pk, "sticker", sticker=kind)


@transaction.atomic
def remove_update(session: LiveSession, update_id: str) -> None:
    """Take a timeline entry back while live (an automatic photo that came out wrong).
    Its files go once the transaction commits."""
    session = _lock_live(session)
    update = LiveUpdate.objects.filter(session=session, pk=update_id).first()
    if update is None:
        raise NotFound("No such moment in this session.")
    names = [name for name in (update.image.name, update.thumbnail.name) if name]
    update.delete()
    session.save(update_fields=["updated_at"])
    transaction.on_commit(lambda: _delete_files(names))
    realtime.announce(session.pk)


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

    transaction.on_commit(lambda: _delete_files(names))
