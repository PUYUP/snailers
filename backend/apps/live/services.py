"""Starting, updating, finishing and cancelling live sessions."""

import datetime as dt
import uuid
from collections.abc import Collection
from typing import Any

from django.db import IntegrityError, transaction
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import NotFound, ValidationError

from apps.activity import services as activity
from apps.activity.models import Activity
from apps.collection import services as collection
from apps.collection.models import Item
from apps.core.media import forget_files
from apps.core.uploads import claimed
from apps.feed.models import Sticker
from apps.live import plans, realtime
from apps.live.models import LiveSession, LiveUpdate
from apps.notifications import services as notifications
from apps.notifications.models import Notification
from apps.people import services as people
from apps.users.models import User


@transaction.atomic
def start(
    owner: User,
    *,
    name: str,
    planned: uuid.UUID | None = None,
    guests: Collection[str] = (),
    **fields: Any,
) -> LiveSession:
    """A draft creation and its session. One live session per person at a time. `planned`:
    the plan it comes from; without one, the plan for about now if there is any. `guests`:
    the usernames of whom it's for, when it's for chosen people."""
    if LiveSession.objects.filter(owner=owner, ended_at__isnull=True).exists():
        raise ValidationError(_("You're already live. Finish or cancel that session first."))
    creation = collection.create_item(
        owner, kind=Item.Kind.CREATION, name=name, draft=True, **fields
    )
    try:
        with transaction.atomic():
            session = LiveSession.objects.create(owner=owner, creation=creation)
    except IntegrityError as error:  # a concurrent start won the race
        raise ValidationError(_("You're already live.")) from error
    if creation.visibility == Item.Visibility.PUBLIC:
        plans.begin(session, planned)  # first: who asked for it hears about it once
    if guests:
        people.choose(creation, add=guests, tell=False)  # by `record`, like followers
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
        raise ValidationError(_("This session has ended."))
    return locked


@transaction.atomic
def change(session: LiveSession, *, status: str | None = None, **fields: Any) -> LiveSession:
    """While it goes on: what the maker is doing (`status`), and the creation's name,
    visibility, sensitivity and pack."""
    session = _lock_live(session)
    if status is not None:
        session.status = status
        session.save(update_fields=["status", "updated_at"])
    if fields:
        before = session.creation.visibility
        session.creation = collection.update_item(session.creation, session.owner, **fields)
        if (now := session.creation.visibility) != before:
            realtime.look_again(session.pk)
            if now == Item.Visibility.PUBLIC:
                plans.begin(session)
            # Each of them once, however often it changes.
            notifications.notify_followers(
                session.owner,
                Notification.Type.FOLLOWING_WENT_LIVE,
                session.creation,
                live_session=session,
            )
    realtime.announce(session.pk)
    return session


def add_update(
    session: LiveSession,
    *,
    note: str = "",
    photo: str | None = None,
    client_id: uuid.UUID | None = None,
    taken_at: dt.datetime | None = None,
    video_ms: int | None = None,
    video_heard: bool = False,
    video_going: bool = False,
    video_parts: list[int] | None = None,
) -> LiveUpdate:
    """A timeline entry: a note, a photo (the token of one the app uploaded, see
    `apps.core.uploads`), or both. If the entry doesn't make it into the database, its
    photo is removed again. Sent again with the same `client_id`, it's the one that's
    already there. A video (`video_ms`) is one too, and grows while it's recorded: sent again
    it's as long as it says now, with the newest still of it."""
    if not note and photo is None and video_ms is None:
        raise ValidationError(_("Add a photo or a note."))
    video = (video_ms, video_heard, video_going, video_parts)
    if client_id is not None:
        if sent := LiveUpdate.objects.filter(pk=client_id).first():
            _same_session(sent, session)
            return sent if video_ms is None else _go_on(session, sent, video, photo)
        update = LiveUpdate(id=client_id, note=note)
    else:
        update = LiveUpdate(note=note)
    _as_video(update, video)
    if taken_at is not None:
        update.created_at = min(max(taken_at, session.started_at), timezone.now())
    try:
        if photo is None:
            return _put_on(session, update)
        with claimed(session.owner, photo, "live") as stored:
            update.image, update.thumbnail = stored.image, stored.thumbnail
            update.aspect_ratio = stored.aspect_ratio
            return _put_on(session, update)
    except IntegrityError, ValidationError:
        # The same one arrived twice at once: the other has the photo.
        if client_id and (sent := LiveUpdate.objects.filter(pk=client_id).first()):
            return _same_session(sent, session)
        raise


def _put_on(session: LiveSession, update: LiveUpdate) -> LiveUpdate:
    with transaction.atomic():
        update.session = _lock_live(session)
        update.save(force_insert=True)
        update.session.save(update_fields=["updated_at"])
        realtime.announce(update.session.pk)
        if update.image and update.session.offered_at is None:
            session_id = str(session.pk)
            transaction.on_commit(lambda: _offer_later(session_id))
    return update


type _Video = tuple[int | None, bool, bool, list[int] | None]


def _as_video(update: LiveUpdate, video: _Video) -> None:
    update.video_ms, update.video_heard, update.video_going, update.video_parts = video


def _go_on(
    session: LiveSession, update: LiveUpdate, video: _Video, photo: str | None
) -> LiveUpdate:
    """The video is longer by now. Its last still is the one that's shown."""
    known = (update.video_ms, update.video_heard, update.video_going, update.video_parts)
    if update.image and video == known:
        return update  # the answer didn't arrive the last time
    if photo is None:
        return _longer(session, update.pk, video)
    with claimed(session.owner, photo, "live") as still:
        return _longer(session, update.pk, video, still)


@transaction.atomic
def _longer(
    session: LiveSession,
    update_id: uuid.UUID,
    video: _Video,
    still: collection.StoredPhoto | None = None,
) -> LiveUpdate:
    locked = _lock_live(session)
    update = LiveUpdate.objects.select_for_update().get(pk=update_id)
    if update.video_ms is None:
        raise ValidationError(_("This moment isn't a video."))
    _as_video(update, video)
    before = [name for name in (update.image.name, update.thumbnail.name) if name]
    if still is not None:
        update.image, update.thumbnail = still.image, still.thumbnail
        update.aspect_ratio = still.aspect_ratio
    update.save()
    locked.save(update_fields=["updated_at"])
    if still is not None:
        forget_files(before)
    realtime.announce(locked.pk)
    return update


def _offer_later(session_id: str) -> None:
    from apps.notifications.tasks import offer_live

    offer_live.delay(session_id)


def _same_session(update: LiveUpdate, session: LiveSession) -> LiveUpdate:
    if update.session_id != session.pk:
        raise ValidationError(_("This moment belongs to another session."))
    return update


@transaction.atomic
def finish(
    session: LiveSession,
    actor: User,
    *,
    visibility: str | None = None,
    occurred_at: dt.datetime | None = None,
) -> LiveSession:
    """Publish the creation with every timeline photo, for whoever `visibility` says: many a
    session is private and only its result is shown, or the other way round. Without photos of
    its own, the last one becomes its cover. `occurred_at`: when it ended, for what is told
    only now."""
    session = _lock_live(session)
    session.finished = True
    _end(session, occurred_at)
    if visibility is not None:
        # Not by `change`: nobody is told that someone is live who has just stopped.
        session.creation = collection.update_item(
            session.creation, actor, visibility=visibility, announce=False
        )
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
def cancel(session: LiveSession, *, occurred_at: dt.datetime | None = None) -> LiveSession:
    """End without publishing: the creation stays a draft (Me → Drafts)."""
    session = _lock_live(session)
    _end(session, occurred_at)
    realtime.announce(session.pk, "ended")
    return session


def _end(session: LiveSession, occurred_at: dt.datetime | None) -> None:
    session.updates.filter(video_going=True).update(video_going=False)
    session.ended_at = max(occurred_at or timezone.now(), session.started_at)
    session.minutes = session.active_minutes()
    session.save(update_fields=["ended_at", "minutes", "finished", "updated_at"])


def stick(session: LiveSession, user: User, kind: str) -> None:
    """A sticker flying over the stage for everyone watching, as often as they like; the
    first of its kind also stays on the creation. The maker is there: no notification."""
    if not session.is_live:
        raise ValidationError(_("This session has ended."))
    if session.owner_id == user.pk:
        raise ValidationError(_("Stickers come from the people watching."))
    Sticker.objects.get_or_create(user=user, item=session.creation, kind=kind)
    realtime.send(session.pk, "sticker", sticker=kind)


def cover(session: LiveSession, moment: uuid.UUID, photo: str) -> LiveSession:
    """Another picture out of one of its videos, chosen by its maker: the video is shown by it
    from now on, and so is the creation. `photo`: the token of an upload that's done."""
    with claimed(session.owner, photo, "live") as still, transaction.atomic():
        session = LiveSession.objects.select_for_update().get(pk=session.pk)
        if not session.finished:
            raise ValidationError(_("This session hasn't been published yet."))
        update = LiveUpdate.objects.select_for_update().filter(session=session, pk=moment).first()
        if update is None or update.video_ms is None:
            raise NotFound(_("No such moment in this session."))
        before = [name for name in (update.image.name, update.thumbnail.name) if name]
        collection.set_cover(
            session.creation, session.owner, still, instead_of=update.image.name or ""
        )
        update.image, update.thumbnail = still.image, still.thumbnail
        update.aspect_ratio = still.aspect_ratio
        update.save(update_fields=["image", "thumbnail", "aspect_ratio"])
        session.save(update_fields=["updated_at"])
        forget_files(before)
    return session


@transaction.atomic
def remove_update(session: LiveSession, update_id: str) -> None:
    """Take a timeline entry back while live (an automatic photo that came out wrong).
    Its files go once the transaction commits."""
    session = _lock_live(session)
    update = LiveUpdate.objects.filter(session=session, pk=update_id).first()
    if update is None:
        raise NotFound(_("No such moment in this session."))
    names = [name for name in (update.image.name, update.thumbnail.name) if name]
    update.delete()
    session.save(update_fields=["updated_at"])
    forget_files(names)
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

    forget_files(names)
