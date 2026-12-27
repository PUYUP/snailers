"""The short video of a finished session: asked for by the maker, made by a worker."""

import datetime as dt
import hashlib
import logging
import uuid
from dataclasses import dataclass

from django.core.files.base import ContentFile
from django.core.files.storage import default_storage
from django.db import transaction
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import APIException, ValidationError

from apps.collection.models import Item
from apps.feed.api.v1.serializers import profile_of
from apps.live import film
from apps.live.models import LiveSession, LiveVideo, VideoUse
from apps.pro import plans
from apps.users.models import User

logger = logging.getLogger(__name__)

LOOK = "1"  # raise it when `film` draws differently: old videos are then made again
# Longer than the worker's own limit: whatever was making it is gone.
GIVEN_UP = dt.timedelta(minutes=6)


@dataclass(frozen=True)
class _Outline:
    """A `film.Story` with the names of the photos instead of the photos."""

    name: str
    maker: str
    facts: tuple[str, ...]
    shots: tuple[tuple[str, int, str], ...]  # photo, minutes since the start, note
    finished: str

    def key(self, *, logo: bool) -> str:
        shown = (LOOK, self) if logo else (LOOK, self, "no logo")
        return hashlib.sha256(repr(shown).encode()).hexdigest()


def _outline(session: LiveSession) -> _Outline | None:
    """Null without a photo to show."""
    creation = session.creation
    photos = list(creation.photos.all())
    captions = {photo.image.name: photo.caption for photo in photos}
    updates = [update for update in session.updates.all() if update.image]
    if not updates:
        return None
    # The maker may have changed a caption since (it holds less than a note does).
    shots = [
        (
            str(update.image.name),
            max(0, int((update.created_at - session.started_at).total_seconds() // 60)),
            captions.get(update.image.name) or update.note,
        )
        for update in updates
    ]
    used = {
        usage.material_id: usage.material.kind
        for usage in creation.materials_used.select_related("material").filter(
            reversal__isnull=True
        )
    }
    tools = sum(kind == Item.Kind.DURABLE for kind in used.values())
    minutes = round(session.active_minutes())
    facts = [film.elapsed(minutes)] if minutes else []
    for count, word in ((len(used) - tools, "material"), (tools, "tool")):
        if count:
            facts.append(f"{count} {word}{'' if count == 1 else 's'}")
    profile = profile_of(session.owner)
    return _Outline(
        name=creation.name,
        maker=f"@{profile.handle}" if profile and profile.handle else session.owner.name,
        facts=tuple(facts),
        shots=tuple(film.pick(shots)),
        finished=str(photos[0].image.name) if photos else shots[-1][0],
    )


def current(session: LiveSession) -> LiveVideo | None:
    """The video as it stands; null if there's none or it shows what has changed since."""
    video = LiveVideo.objects.filter(session=session).first()
    if video is None:
        return None
    outline = _outline(session)
    # Made without the logo while they had PRO: that one stays theirs.
    looks = [False] if plans.is_member(session.owner) else [True, False]
    if outline is None or video.made_from not in {outline.key(logo=logo) for logo in looks}:
        return None
    if video.state == LiveVideo.State.MAKING and video.asked_at < timezone.now() - GIVEN_UP:
        video.state = LiveVideo.State.FAILED
    return video


@dataclass(frozen=True)
class Allowance:
    """How many videos someone can have made this month (in UTC), and has."""

    limit: int | None  # None: as many as they like
    used: int
    renews_at: dt.datetime
    made: list[VideoUse]
    pro_limit: int = plans.PRO_VIDEOS

    @property
    def is_used_up(self) -> bool:
        return self.limit is not None and self.used >= self.limit


def allowance(user: User) -> Allowance:
    now = timezone.now().astimezone(dt.UTC)
    month = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    made = list(user.video_uses.filter(made_at__gte=month).order_by("made_at"))
    # On their way: they count as soon as they're asked for, and no more once they fail.
    making = (
        LiveVideo.objects.filter(
            session__owner=user, state=LiveVideo.State.MAKING, asked_at__gte=now - GIVEN_UP
        )
        .exclude(session__in=user.video_uses.values("session_id"))
        .count()
    )
    return Allowance(
        limit=plans.videos_a_month(user),
        used=len(made) + making,
        renews_at=(month + dt.timedelta(days=32)).replace(day=1),
        made=made,
    )


class VideosUsedUp(APIException):
    status_code = 402
    default_code = "videos_used_up"
    default_detail = "You've made all of this month's videos."


@transaction.atomic
def ask(session: LiveSession) -> LiveVideo:
    """The video, made anew unless it's there or on its way already."""
    # One at a time for each maker, or two asked for together could both be the last one.
    owner = User.objects.select_for_update(no_key=True).get(pk=session.owner_id)
    session = LiveSession.objects.select_for_update().get(pk=session.pk)
    if session.is_live:
        raise ValidationError(_("The video can be made once you've finished."))
    outline = _outline(session)
    if outline is None:
        raise ValidationError(_("There are no photos from this session to make a video of."))
    video = current(session)
    if video is not None and video.state != LiveVideo.State.FAILED:
        return video
    counted = VideoUse.objects.filter(session_id=session.pk).exists()
    if not counted and allowance(owner).is_used_up:
        raise VideosUsedUp
    old = LiveVideo.objects.filter(session=session).first()
    if old is not None and (name := old.file.name):
        transaction.on_commit(lambda: default_storage.delete(name))
    video, _created = LiveVideo.objects.update_or_create(
        session=session,
        defaults={
            "state": LiveVideo.State.MAKING,
            "file": "",
            "made_from": outline.key(logo=not plans.is_member(owner)),
            "asked_at": timezone.now(),
        },
    )
    from apps.live.tasks import make_video

    pk, key = video.pk, video.made_from
    transaction.on_commit(lambda: make_video.delay(pk, key))
    return video


def _read(name: str) -> bytes:
    with default_storage.open(name) as file:
        return file.read()


def make(video_id: int, key: str) -> None:
    """In the worker. Asked for again meanwhile, or gone: this one is no longer wanted."""
    wanted = LiveVideo.objects.filter(pk=video_id, made_from=key, state=LiveVideo.State.MAKING)
    video = wanted.select_related("session__creation", "session__owner").first()
    if video is None:
        return
    try:
        outline = _outline(video.session)
        logos = {outline.key(logo=logo): logo for logo in (True, False)} if outline else {}
        if outline is None or key not in logos:
            wanted.delete()
            return
        movie = film.render(
            film.Story(
                name=outline.name,
                maker=outline.maker,
                facts=outline.facts,
                shots=tuple(film.Shot(_read(n), m, note) for n, m, note in outline.shots),
                finished=_read(outline.finished),
                logo=logos[key],
            )
        )
    except Exception:  # and the worker's time limit: they can ask again
        logger.exception("live video failed", extra={"video": video_id})
        wanted.update(state=LiveVideo.State.FAILED)
        return
    name = default_storage.save(f"live/videos/{uuid.uuid4().hex}.mp4", ContentFile(movie))
    with transaction.atomic():
        ready = wanted.update(state=LiveVideo.State.READY, file=name)
        if ready:
            VideoUse.objects.get_or_create(
                session_id=video.session_id,
                defaults={"owner_id": video.session.owner_id, "made_at": video.asked_at},
            )
    if not ready:
        default_storage.delete(name)
