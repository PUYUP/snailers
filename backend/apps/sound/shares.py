"""What others hear of how something was made (docs/sound.md). The whole recording stays with
its maker; excerpts come from their phone as one file. All of it: `cloud.share_full`."""

import datetime as dt
import uuid
from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from typing import Any

from django.core import signing
from django.core.files.storage import default_storage
from django.db import transaction
from django.db.models import Q
from django.http import HttpRequest
from django.utils import timezone
from rest_framework.exceptions import APIException, NotFound, ValidationError

from apps.collection.models import Item
from apps.core import uploads
from apps.core.media import forget_files
from apps.journal.models import Post
from apps.live.models import LiveSession
from apps.pro import plans
from apps.sound.handovers import CONTENT_TYPE
from apps.sound.models import Kind, Share, ShareUse
from apps.users.models import User

MOST_PARTS = 60
MOST_MS = 16 * 60 * 1000  # of one creation: excerpts, not the evening
MAX_BYTES = 12 * 1024 * 1024
MOST_COUNTED = 200
_TOKEN = "sound.share.token"  # noqa: S105 (a salt)


@dataclass(frozen=True)
class Allowance:
    """Of how many creations someone can share excerpts this month (in UTC), and did."""

    limit: int | None  # None: as many as they like
    used: int
    renews_at: dt.datetime

    @property
    def is_used_up(self) -> bool:
        return self.limit is not None and self.used >= self.limit


def allowance(user: User) -> Allowance:
    month = timezone.now().astimezone(dt.UTC)
    month = month.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    return Allowance(
        limit=plans.sounds_a_month(user),
        used=ShareUse.objects.filter(owner=user, made_at__gte=month).count(),
        renews_at=(month + dt.timedelta(days=32)).replace(day=1),
    )


def counted(user: User) -> list[str]:
    """What can be shared again, or anew, when this month's creations are used up: what was
    counted already, and the pages that are in one post with something of which the sound is
    shared. The last ones first."""
    before = ShareUse.objects.filter(owner=user).order_by("-pk")
    found = dict.fromkeys(before.values_list("about", flat=True)[:MOST_COUNTED])
    shared = Post.objects.filter(owner=user, removed_at=None, creation__sounds__owner=user)
    for post in shared.distinct().order_by("-pk")[:MOST_COUNTED]:
        found |= dict.fromkeys([post.key, *(one["page"] for one in post.more)])
    return list(found)


class SoundsUsedUp(APIException):
    status_code = 402
    default_code = "sounds_used_up"
    default_detail = "You've shared the sound of all this month's creations."


def start(owner: User, size: int, request: HttpRequest | None = None) -> dict[str, str]:
    incoming = f"incoming/{uuid.uuid4().hex}.m4a"
    token = signing.dumps({"o": str(owner.pk), "f": incoming, "s": size}, salt=_TOKEN)
    return {"url": uploads.address(incoming, size, request, CONTENT_TYPE), "token": token}


def made_with(owner: User, kind: str, about: str) -> Item | None:
    """What others see that this sound belongs to; none while there's no such thing."""
    if kind == Kind.LIVE:
        try:
            wanted = uuid.UUID(about)
        except ValueError:
            return None
        found = LiveSession.objects.filter(owner=owner, pk=wanted, finished=True)
        session = found.select_related("creation").first()
        return session.creation if session else None
    post = (
        Post.objects.filter(owner=owner, removed_at=None, creation__isnull=False)
        .filter(Q(key=about) | Q(more__contains=[{"page": about}]))
        .select_related("creation")
        .first()
    )
    return post.creation if post else None


def excerpts(
    owner: User,
    token: str,
    *,
    kind: str,
    about: str,
    parts: Sequence[dict[str, int]],
    levels: bytes,
) -> Share:
    """Others hear these from now on, in place of what they heard before. 404 while others
    have nothing to see yet that it belongs to: the app tries again later."""
    refused = ValidationError({"token": ["This upload can't be used. Send it again."]})
    try:
        data = signing.loads(token, salt=_TOKEN, max_age=uploads.TOKEN_SECONDS)
    except signing.BadSignature as error:
        raise refused from error
    if data["o"] != str(owner.pk):
        raise refused
    with transaction.atomic():
        # One at a time, or two at once could both be the last one of the month.
        User.objects.select_for_update(no_key=True).get(pk=owner.pk)
        creation = made_with(owner, kind, about)
        if creation is None:
            raise NotFound("There's nothing to be seen yet that this belongs to.")
        mine = {"owner": owner, "kind": kind, "about": about}
        # Several pages of one post are one creation.
        if not (
            ShareUse.objects.filter(**mine).exists()
            or Share.objects.filter(owner=owner, creation=creation).exists()
        ):
            if allowance(owner).is_used_up:
                raise SoundsUsedUp
            ShareUse.objects.create(**mine)
        try:
            start_of_it, size = uploads.head(data["f"])
        except ValidationError as error:
            raise refused from error
        if size != data["s"] or start_of_it[4:8] != b"ftyp":
            raise refused
        file = uploads.move(data["f"], f"sound/shared/{uuid.uuid7().hex}.m4a")
        try:
            return put(
                mine,
                creation=creation,
                heard=Share.Heard.EXCERPTS,
                file=file,
                size=size,
                ms=sum(part["ms"] for part in parts),
                parts=[{key: part[key] for key in ("at", "began", "ms")} for part in parts],
                levels=levels,
            )
        except BaseException:
            default_storage.delete(file)
            raise


def put(mine: dict[str, Any], **values: Any) -> Share:
    old = Share.objects.filter(**mine).values_list("file", flat=True).first()
    share, _created = Share.objects.update_or_create(**mine, defaults=values)
    if old and old != values.get("file"):
        forget_files([old])
    return share


def take_back(owner: User, kind: str, about: str) -> None:
    """Only the maker hears it again. Its file goes with the row (`signals`)."""
    for share in Share.objects.filter(owner=owner, kind=kind, about=about):
        share.delete()


def belong_to(item: Item, pages: Iterable[str]) -> None:
    """The pages of a post changed: a sound is only with a page that's in it."""
    for share in Share.objects.filter(creation=item, kind=Kind.PAGE).exclude(about__in=pages):
        share.delete()


def with_creation(item: Item) -> list[dict[str, Any]]:
    """What there is to be heard with it, each with the number of the page it's of (0 for what
    was made live)."""
    shares = list(Share.objects.filter(creation=item))
    if not shares:
        return []
    places = {str(share.about): 0 for share in shares if share.kind == Kind.LIVE}
    if item.kind == Item.Kind.PAGE and (
        post := Post.objects.filter(creation=item, removed_at=None).first()
    ):
        pages = [post.key, *(one["page"] for one in post.more)]
        places |= {page: at for at, page in enumerate(pages)}
    found = [
        {"page": places[share.about], "share": share} for share in shares if share.about in places
    ]
    return sorted(found, key=lambda one: one["page"])
