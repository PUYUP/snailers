from itertools import islice
from typing import Any

from django.db import models
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.api.v1.serializers import MOST_TAGS, PackField
from apps.collection.models import Item, Usage
from apps.collection.sharing import is_shared, share_url
from apps.core.api.timed import ClientTimed
from apps.core.media import shown_url, signed_url
from apps.feed.api.v1.serializers import AuthorSerializer
from apps.feed.models import Follow, Sticker
from apps.live import queries, realtime
from apps.live.models import LiveSession, LiveUpdate, LiveVideo, PlannedLive, VideoUse
from apps.modules.registry import DEFAULT as DEFAULT_MODULE
from apps.modules.registry import Module
from apps.people.models import Guest
from apps.people.services import MOST_GUESTS


class LiveSessionSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    author = AuthorSerializer(source="owner")
    creation_id = serializers.UUIDField()
    module = serializers.ChoiceField(Module.choices, source="creation.module")
    name = serializers.CharField(source="creation.name")
    sensitive = serializers.BooleanField(source="creation.sensitive")
    visibility = serializers.ChoiceField(Item.Visibility.choices, source="creation.visibility")
    pack = serializers.CharField(
        source="creation.pack", help_text="The washi pack it wears; empty for the everyday one."
    )
    status = serializers.CharField()
    started_at = serializers.DateTimeField()
    ended_at = serializers.DateTimeField(allow_null=True)
    finished = serializers.BooleanField(help_text="Ended by publishing the creation.")
    is_live = serializers.BooleanField()
    watching = serializers.SerializerMethodField(
        help_text="People other than the maker with it open now (live updates: /ws/live/<id>/)."
    )
    mine = serializers.SerializerMethodField()
    cover = serializers.SerializerMethodField(help_text="Latest timeline photo, signed; or null.")
    photos = serializers.SerializerMethodField(
        help_text="The latest timeline photos (at most 5), oldest first: signed thumbnail URLs."
    )
    materials_used = serializers.SerializerMethodField()
    material_photos = serializers.SerializerMethodField(
        help_text="Of the materials and tools used last (at most 4), those the viewer may see: "
        "signed thumbnail URLs."
    )

    def get_watching(self, session: LiveSession) -> int:
        return realtime.watchers(session.pk) if session.is_live else 0

    def get_mine(self, session: LiveSession) -> bool:
        request = self.context.get("request")
        return request is not None and session.owner_id == request.user.pk

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_cover(self, session: LiveSession) -> str | None:
        latest = _latest_photos(session)[-1:]
        return _small(latest[0], self.context.get("request")) if latest else None

    @extend_schema_field(serializers.ListField(child=serializers.URLField()))
    def get_photos(self, session: LiveSession) -> list[str | None]:
        request = self.context.get("request")
        latest = _latest_photos(session)[-queries.PHOTOS_ON_CARDS :]
        return [_small(photo, request) for photo in latest]

    @extend_schema_field(serializers.ListField(child=serializers.URLField()))
    def get_material_photos(self, session: LiveSession) -> list[str]:
        mine = self.get_mine(session)
        latest = sorted(_session_usages(session), key=lambda usage: usage.occurred_at, reverse=True)
        # Each once, however often it was used.
        materials = {
            usage.material_id: usage.material
            for usage in latest
            if mine or is_shared(usage.material)
        }
        request = self.context.get("request")
        photos = (_thumbnail(material, request) for material in materials.values())
        return list(islice((photo for photo in photos if photo), 4))

    def get_materials_used(self, session: LiveSession) -> int:
        return len(_session_usages(session))


def _latest_photos(session: LiveSession) -> list[LiveUpdate]:
    photos = [update for update in session.updates.all() if update.image]
    return sorted(photos, key=lambda update: (update.created_at, update.pk))


def _small(photo: LiveUpdate, request: Any) -> str | None:
    return shown_url(photo.thumbnail or photo.image, request)


def _session_usages(session: LiveSession) -> list[Usage]:
    return [
        usage
        for usage in session.creation.materials_used.all()
        if usage.occurred_at >= session.started_at and not hasattr(usage, "reversal")
    ]


def note_of(update: LiveUpdate, captions: dict[str | None, str]) -> str:
    """Its words, as the maker last wrote them."""
    caption = captions.get(update.image.name) if update.image else None
    return update.note if caption is None or caption == update.note[:300] else caption


def _thumbnail(material: Item, request: Any) -> str | None:
    cover = next(iter(material.photos.all()), None)
    return shown_url(cover.thumbnail or cover.image, request) if cover else None


class TimelineKind(models.TextChoices):
    UPDATE = "update"  # a photo and/or note the maker added
    MATERIAL = "material"  # a material or tool used in the creation


class TimelineEntrySerializer(serializers.Serializer[Any]):
    """One moment of a session. `kind`: photo or note (added by the maker), or material
    (used in the creation). Private materials show without a name to others."""

    id = serializers.CharField()
    kind = serializers.ChoiceField(TimelineKind.choices)
    at = serializers.DateTimeField()
    note = serializers.CharField(allow_blank=True)
    image = serializers.URLField(allow_null=True)
    thumbnail = serializers.URLField(
        allow_null=True, help_text="Of the photo, or of the material used."
    )
    aspect_ratio = serializers.FloatField(
        allow_null=True, help_text="Width / height of the photo; null without one."
    )
    video_ms = serializers.IntegerField(
        allow_null=True,
        help_text="Of a video of mine: so long, its pauses left out. It stays on my phone; the "
        "photo is a still of it, null while there's none yet. Of someone else's only while it's "
        "recorded. Null for everything else.",
    )
    video_heard = serializers.BooleanField(help_text="A video with its own sound.")
    video_going = serializers.BooleanField(help_text="A video that's still being recorded.")
    video_parts = serializers.ListField(
        child=serializers.IntegerField(),
        help_text="Of a video of mine: its parts, with the pauses between them. Each is two "
        "numbers: when it begins, in milliseconds from `at` on, and how long it is.",
    )
    material_name = serializers.CharField(allow_null=True, help_text="Null if private.")
    material_kind = serializers.CharField(
        allow_null=True, help_text="consumable / durable / creation, for material entries."
    )
    part_name = serializers.CharField(allow_null=True)
    quantity = serializers.IntegerField(allow_null=True)


class LiveSessionDetailSerializer(LiveSessionSerializer):
    timeline = serializers.SerializerMethodField(help_text="Oldest first.")
    is_following = serializers.SerializerMethodField(help_text="I follow its maker.")
    share_url = serializers.SerializerMethodField(
        help_text="Its link, also while it's live; null when it's private. Whoever may not see "
        "it finds a door there (`people/door/`)."
    )
    asking = serializers.SerializerMethodField(
        help_text="How many want to come in; only its maker is told."
    )

    def get_share_url(self, session: LiveSession) -> str | None:
        return share_url(session.creation, self.context.get("request"), live=session.is_live)

    def get_asking(self, session: LiveSession) -> int:
        asked = Guest.objects.filter(item=session.creation_id, state=Guest.State.ASKED)
        return asked.count() if self.get_mine(session) else 0

    def get_is_following(self, session: LiveSession) -> bool:
        request = self.context.get("request")
        if request is None or self.get_mine(session):
            return False
        return Follow.objects.filter(follower=request.user, followed=session.owner_id).exists()

    @extend_schema_field(TimelineEntrySerializer(many=True))
    def get_timeline(self, session: LiveSession) -> list[dict[str, Any]]:
        request = self.context.get("request")
        mine = self.get_mine(session)
        photos = [] if session.is_live else list(session.creation.photos.all())
        # The maker may have changed a caption since (it holds less than a note does).
        captions = {photo.image.name: photo.caption for photo in photos}
        entries: list[dict[str, Any]] = [
            {
                "id": str(update.id),
                "kind": "update",
                "at": update.created_at,
                "note": note_of(update, captions),
                "image": shown_url(update.image, request),
                "thumbnail": shown_url(update.thumbnail or update.image, request),
                "aspect_ratio": update.aspect_ratio if update.image else None,
                # For others the still is a photo like any other, once it's recorded.
                "video_ms": update.video_ms if mine or update.video_going else None,
                "video_heard": update.video_heard and (mine or update.video_going),
                "video_going": update.video_going,
                "video_parts": update.video_parts or [] if mine else [],
                "material_name": None,
                "material_kind": None,
                "part_name": None,
                "quantity": None,
            }
            for update in session.updates.all()
            if mine or update.video_ms is None or update.video_going or update.image
        ]
        # Photos of the finished work, added to the creation itself.
        shown = {update.image.name for update in session.updates.all()}
        entries += [
            {
                "id": str(photo.id),
                "kind": "update",
                "at": min(photo.created_at, session.ended_at or photo.created_at),
                "note": photo.caption,
                "image": shown_url(photo.image, request),
                "thumbnail": shown_url(photo.thumbnail or photo.image, request),
                "aspect_ratio": photo.aspect_ratio,
                "video_ms": None,
                "video_heard": False,
                "video_going": False,
                "video_parts": [],
                "material_name": None,
                "material_kind": None,
                "part_name": None,
                "quantity": None,
            }
            for photo in photos
            if photo.image.name not in shown
        ]
        for usage in _session_usages(session):
            visible = mine or is_shared(usage.material)
            entries.append(
                {
                    "id": str(usage.id),
                    "kind": "material",
                    "at": usage.occurred_at,
                    "note": usage.note if visible else "",
                    "image": None,
                    "thumbnail": _thumbnail(usage.material, request) if visible else None,
                    "aspect_ratio": None,
                    "video_ms": None,
                    "video_heard": False,
                    "video_going": False,
                    "video_parts": [],
                    "material_name": usage.material.name if visible else None,
                    "material_kind": usage.material.kind,
                    "part_name": (usage.part.name or None) if visible and usage.part else None,
                    "quantity": usage.quantity,
                }
            )
        entries.sort(key=lambda entry: entry["at"])
        return TimelineEntrySerializer(entries, many=True).data  # type: ignore[return-value]


class StartSerializer(serializers.Serializer[Any]):
    module = serializers.ChoiceField(
        Module.choices, default=DEFAULT_MODULE, help_text="The hobby it belongs to."
    )
    name = serializers.CharField(max_length=200, help_text="What you're making.")
    visibility = serializers.ChoiceField(
        Item.Visibility.choices,
        default=Item.Visibility.PRIVATE,
        help_text="Private: only you. Selected: the people you choose. Followers: yours. "
        "Unlisted: only by link. Public: listed under Live.",
    )
    guests = serializers.ListField(
        child=serializers.CharField(max_length=40),
        required=False,
        max_length=MOST_GUESTS,
        help_text="The usernames of those it's for, when it's for chosen people.",
    )
    sensitive = serializers.BooleanField(default=False)
    tags = serializers.ListField(
        child=serializers.CharField(max_length=50), required=False, max_length=MOST_TAGS
    )
    pack = PackField(required=False, help_text="The washi pack it wears.")
    planned = serializers.UUIDField(
        required=False,
        help_text="The plan it comes from. Without it: my plan for about now, if any.",
    )


class PlannedLiveSerializer(serializers.Serializer[Any]):
    """A live session told of in advance."""

    id = serializers.UUIDField(
        required=False, help_text="May be chosen by the app: the same one twice is a conflict."
    )
    author = AuthorSerializer(source="owner", read_only=True)
    module = serializers.ChoiceField(Module.choices, default=DEFAULT_MODULE)
    name = serializers.CharField(max_length=200, help_text="What will be made.")
    starts_at = serializers.DateTimeField()
    mine = serializers.SerializerMethodField()
    waiting = serializers.IntegerField(read_only=True, help_text="People who want a reminder.")
    reminded = serializers.BooleanField(read_only=True, help_text="I'm one of them.")

    def get_mine(self, planned: PlannedLive) -> bool:
        request = self.context.get("request")
        return request is not None and planned.owner_id == request.user.pk


class ChangeSerializer(serializers.Serializer[Any]):
    """Only what's sent changes."""

    status = serializers.CharField(
        max_length=140, allow_blank=True, required=False, help_text="What I'm doing right now."
    )
    name = serializers.CharField(max_length=200, required=False)
    visibility = serializers.ChoiceField(Item.Visibility.choices, required=False)
    sensitive = serializers.BooleanField(required=False)
    pack = PackField(required=False, help_text="The washi pack it wears.")


class EndLiveSerializer(ClientTimed):
    """`occurred_at`: when it ended, if the phone had no connection then."""


class FinishSerializer(EndLiveSerializer):
    visibility = serializers.ChoiceField(
        Item.Visibility.choices,
        required=False,
        help_text="Who sees the creation from now on. Without it: whoever could watch.",
    )


class LiveStickerSerializer(serializers.Serializer[Any]):
    sticker = serializers.ChoiceField(Sticker.Kind.choices)


class VideoState(models.TextChoices):
    NONE = "none"  # never asked for, or the creation has changed since
    MAKING = "making"
    READY = "ready"
    FAILED = "failed"


class LiveVideoSerializer(serializers.Serializer[Any]):
    state = serializers.ChoiceField(VideoState.choices)
    url = serializers.SerializerMethodField(help_text="Signed; null until it is ready.")

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_url(self, video: LiveVideo) -> str | None:
        if video.state != LiveVideo.State.READY:
            return None
        return signed_url(video.file, self.context.get("request"))


class MadeVideoSerializer(serializers.Serializer[Any]):
    session_id = serializers.UUIDField()
    made_at = serializers.DateTimeField()
    thumbnail = serializers.SerializerMethodField(
        help_text="Of the creation; null if it's gone or has no photo."
    )

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_thumbnail(self, use: VideoUse) -> str | None:
        photo = self.context["covers"].get(use.session_id)
        return photo and shown_url(photo.thumbnail or photo.image, self.context.get("request"))


class VideoAllowanceSerializer(serializers.Serializer[Any]):
    """The videos of this month. A session counts once, however often its video is made
    again."""

    limit = serializers.IntegerField(allow_null=True, help_text="Null: as many as you like.")
    used = serializers.IntegerField()
    pro_limit = serializers.IntegerField(help_text="What it would be with snailog PRO.")
    renews_at = serializers.DateTimeField()
    made = MadeVideoSerializer(many=True)


class LiveCoverSerializer(serializers.Serializer[Any]):
    moment = serializers.UUIDField(help_text="The video it's from.")
    photo = serializers.CharField(
        help_text="Of an upload that's done: what `uploads/` called `photo`."
    )


class UpdateSerializer(serializers.Serializer[Any]):
    note = serializers.CharField(max_length=500, required=False, allow_blank=True)
    photo = serializers.CharField(
        required=False, help_text="Of an upload that's done: what `uploads/` called `photo`."
    )
    client_id = serializers.UUIDField(
        required=False,
        help_text="Made up by the app: sending the same one again adds nothing, so a photo "
        "whose answer got lost can safely be sent once more.",
    )
    taken_at = serializers.DateTimeField(
        required=False, help_text="When it really was, for one sent later (default: now)."
    )
    video_ms = serializers.IntegerField(
        required=False,
        min_value=0,
        max_value=24 * 60 * 60 * 1000,
        help_text="It's a video, so long by now, and the photo a still of it. Sent again with the "
        "same `client_id` while it's recorded: it grew, and that's its newest still.",
    )
    video_heard = serializers.BooleanField(default=False, help_text="It has its own sound.")
    video_going = serializers.BooleanField(default=False, help_text="It's still being recorded.")
    video_parts = serializers.ListField(
        child=serializers.IntegerField(min_value=0, max_value=7 * 24 * 60 * 60 * 1000),
        required=False,
        max_length=1000,
        help_text="Its parts by now, with the pauses between them. Each is two numbers: when it "
        "begins, in milliseconds from `taken_at` on, and how long it is.",
    )

    def validate_video_parts(self, parts: list[int]) -> list[int]:
        if len(parts) % 2:
            raise serializers.ValidationError("Each part is two numbers.")
        return parts
