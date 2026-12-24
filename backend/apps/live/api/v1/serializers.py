from typing import Any

from django.db import models
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.models import Item, Usage
from apps.collection.sharing import is_shared
from apps.core.media import signed_url
from apps.feed.api.v1.serializers import AuthorSerializer
from apps.live import realtime
from apps.live.models import LiveSession
from apps.modules.registry import DEFAULT as DEFAULT_MODULE
from apps.modules.registry import Module


class LiveSessionSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    author = AuthorSerializer(source="owner")
    creation_id = serializers.UUIDField()
    module = serializers.ChoiceField(Module.choices, source="creation.module")
    name = serializers.CharField(source="creation.name")
    sensitive = serializers.BooleanField(source="creation.sensitive")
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
    materials_used = serializers.SerializerMethodField()

    def get_watching(self, session: LiveSession) -> int:
        return realtime.watchers(session.pk) if session.is_live else 0

    def get_mine(self, session: LiveSession) -> bool:
        request = self.context.get("request")
        return request is not None and session.owner_id == request.user.pk

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_cover(self, session: LiveSession) -> str | None:
        photos = [u for u in session.updates.all() if u.image]
        if not photos:
            return None
        return signed_url(photos[-1].thumbnail or photos[-1].image, self.context.get("request"))

    def get_materials_used(self, session: LiveSession) -> int:
        return len(_session_usages(session))


def _session_usages(session: LiveSession) -> list[Usage]:
    return [
        usage
        for usage in session.creation.materials_used.all()
        if usage.occurred_at >= session.started_at and not hasattr(usage, "reversal")
    ]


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
    thumbnail = serializers.URLField(allow_null=True)
    aspect_ratio = serializers.FloatField(
        allow_null=True, help_text="Width / height of the photo; null without one."
    )
    material_name = serializers.CharField(allow_null=True, help_text="Null if private.")
    material_kind = serializers.CharField(
        allow_null=True, help_text="consumable / durable / creation, for material entries."
    )
    part_name = serializers.CharField(allow_null=True)
    quantity = serializers.IntegerField(allow_null=True)


class LiveSessionDetailSerializer(LiveSessionSerializer):
    timeline = serializers.SerializerMethodField(help_text="Oldest first.")

    @extend_schema_field(TimelineEntrySerializer(many=True))
    def get_timeline(self, session: LiveSession) -> list[dict[str, Any]]:
        request = self.context.get("request")
        mine = self.get_mine(session)
        entries: list[dict[str, Any]] = [
            {
                "id": str(update.id),
                "kind": "update",
                "at": update.created_at,
                "note": update.note,
                "image": signed_url(update.image, request),
                "thumbnail": signed_url(update.thumbnail or update.image, request),
                "aspect_ratio": update.aspect_ratio if update.image else None,
                "material_name": None,
                "material_kind": None,
                "part_name": None,
                "quantity": None,
            }
            for update in session.updates.all()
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
                    "thumbnail": None,
                    "aspect_ratio": None,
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
        default=Item.Visibility.PUBLIC,
        help_text="Public: listed under Live. Unlisted: only by link. Private: only you.",
    )
    sensitive = serializers.BooleanField(default=False)
    tags = serializers.ListField(child=serializers.CharField(max_length=50), required=False)


class StatusSerializer(serializers.Serializer[Any]):
    status = serializers.CharField(max_length=140, allow_blank=True)


class UpdateSerializer(serializers.Serializer[Any]):
    note = serializers.CharField(max_length=500, required=False, allow_blank=True)
    image = serializers.ImageField(required=False, help_text="Keeps its proportions.")
