"""What people made themselves, on their profiles: shown one by one, to look at or for others
to use too."""

from collections.abc import Iterable, Sequence
from typing import Any

from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, QuerySet
from django.http import HttpRequest
from django.utils import timezone
from django.utils.translation import gettext as _
from rest_framework.exceptions import ValidationError

from apps.core.media import signed_url
from apps.feed.models import Block, Report
from apps.journal.codec import KINDS
from apps.journal.models import Made, Picture, Stamp, Sticker, Taking, Washi
from apps.users.models import User

MOST = 1000  # shown at a time
TAKEN = "_took"  # how the app ends the names of what it took from someone
POSTAGE = "post_"  # ... and begins those of postage stamps

KEPT_AS = {
    Made.Kind.STICKER: "sticker",
    Made.Kind.POSTAGE: "sticker",
    Made.Kind.STAMP: "stamp",
    Made.Kind.WASHI: "washi",
}


def on_profiles() -> Q:
    """Without what a moderator took down."""
    return Q(shown_at__isnull=False, taken_down_at__isnull=True)


def open_to(viewer: User) -> QuerySet[Made]:
    """Not from someone they blocked or who blocked them, nor what they reported."""
    return (
        Made.objects.filter(on_profiles(), owner__is_active=True)
        .exclude(owner__in=Block.objects.filter(blocker=viewer).values("blocked"))
        .exclude(owner__in=Block.objects.filter(blocked=viewer).values("blocker"))
        .exclude(pk__in=Report.objects.filter(user=viewer, made__isnull=False).values("made"))
    )


def seen_by(viewer: User) -> QuerySet[Made]:
    return (
        open_to(viewer)
        .select_related("owner", "owner__profile")
        .annotate(
            times=Count("takings", distinct=True),
            taken=Exists(Taking.objects.filter(made=OuterRef("pk"), user=viewer)),
        )
    )


def of(owner: User, viewer: User, kind: str = "") -> QuerySet[Made]:
    things = seen_by(viewer).filter(owner=owner)
    return things.filter(kind=kind) if kind else things


def counts(owner: User, viewer: User) -> list[dict[str, Any]]:
    """How many of each kind, of those there are."""
    kinds = open_to(viewer).filter(owner=owner).values("kind").order_by()
    return [{"kind": one["kind"], "count": one["n"]} for one in kinds.annotate(n=Count("pk"))]


def _pictures_in(kind: str, row: Any) -> list[str]:
    """Those of its owner; the ones with a slash come with the app."""
    names = row.pictures if kind == Made.Kind.WASHI else [row.key]
    return [name for name in dict.fromkeys(names) if "/" not in name]


def looks(all_made: Iterable[Made], request: HttpRequest | None = None) -> list[dict[str, Any]]:
    """Each with how it is now. Left out is what can't be drawn: something is missing."""
    things = list(all_made)
    owners = {one.owner_id for one in things}
    keys = [one.key for one in things]
    rows: dict[tuple[str, Any, str], Any] = {
        (name, row.owner_id, row.key): row
        for name, model in (("sticker", Sticker), ("stamp", Stamp), ("washi", Washi))
        for row in model._default_manager.filter(owner__in=owners, key__in=keys, removed_at=None)
    }
    found = [
        (one, row, _pictures_in(one.kind, row))
        for one in things
        if (row := rows.get((KEPT_AS[Made.Kind(one.kind)], one.owner_id, one.key)))
    ]
    files = {
        (picture.owner_id, picture.key): picture
        for picture in Picture.objects.filter(
            owner__in=owners, key__in={name for *_, names in found for name in names}
        ).exclude(removed_at__isnull=False)
    }
    return [
        {
            "made": one,
            "look": KINDS[KEPT_AS[Made.Kind(one.kind)]][1].give(row),
            "pictures": [
                {
                    "name": name,
                    "url": signed_url(files[one.owner_id, name].file, request),
                    "size": files[one.owner_id, name].size,
                }
                for name in names
            ],
        }
        for one, row, names in found
        if all((one.owner_id, name) in files for name in names)
    ]


@transaction.atomic
def show(owner: User, kind: str, key: str, *, usable: bool) -> Made:
    """Put something of one's own on one's profile, or change whether others may use it."""
    model = KINDS[KEPT_AS[Made.Kind(kind)]][0]
    row: Any = model._default_manager.filter(owner=owner, key=key, removed_at=None).first()
    if row is None:
        raise ValidationError(_("This isn't saved yet. Try again in a moment."))
    names = _pictures_in(kind, row)
    here = Picture.objects.filter(owner=owner, key__in=names, removed_at=None).count()
    if here < len(names):
        raise ValidationError(_("This isn't saved yet. Try again in a moment."))
    if key.endswith(TAKEN):
        raise ValidationError(_("Someone else made this."))
    if usable and any(name.endswith(TAKEN) for name in names):
        raise ValidationError(_("There's a sticker of someone else on it: it can only be shown."))
    if kind != Made.Kind.WASHI and kind != Made.Kind.STAMP:
        kind = Made.Kind.POSTAGE if key.startswith(POSTAGE) else Made.Kind.STICKER
    made, _new = Made.objects.select_for_update().get_or_create(
        owner=owner, key=key, defaults={"kind": kind}
    )
    if made.taken_down_at:
        raise ValidationError(_("A moderator took this down."))
    if made.shown_at is None:
        if Made.objects.filter(on_profiles(), owner=owner).count() >= MOST:
            raise ValidationError(_("You can't show more than this."))
        made.shown_at = timezone.now()
    made.usable = usable
    made.save()
    return made


def hide(owner: User, keys: Sequence[str]) -> None:
    """Off the profile. Who took it keeps it."""
    Made.objects.filter(owner=owner, key__in=keys).update(shown_at=None)


def take(user: User, made: Made, key: str) -> None:
    """To use on one's own pages. Taking it again after throwing it away counts once."""
    if made.owner_id == user.pk or not made.usable:
        raise ValidationError(_("This can only be looked at."))
    if not key.endswith(TAKEN):
        raise ValidationError({"key": [f"It has to end with {TAKEN}."]})
    Taking.objects.update_or_create(made=made, user=user, defaults={"key": key})


def take_down(made: Made) -> None:
    made.taken_down_at = timezone.now()
    made.save(update_fields=["taken_down_at"])
