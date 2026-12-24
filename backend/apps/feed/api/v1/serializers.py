from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.models import Item, Usage
from apps.collection.sharing import is_shared, share_url
from apps.core.media import signed_url
from apps.feed.models import Report
from apps.modules.registry import Module
from apps.users.models import Profile, User


def profile_of(user: User) -> Profile | None:
    try:
        return user.profile
    except Profile.DoesNotExist:
        return None


class AuthorSerializer(serializers.Serializer[Any]):
    """Who made it. Never the email."""

    handle = serializers.SerializerMethodField(help_text="@handle without the @, or null.")
    name = serializers.SerializerMethodField()
    avatar = serializers.SerializerMethodField(help_text="Signed URL, or null.")

    def get_handle(self, user: User) -> str | None:
        profile = profile_of(user)
        return profile.handle if profile else None

    def get_name(self, user: User) -> str:
        return user.name or "A collector"

    def get_avatar(self, user: User) -> str | None:
        profile = profile_of(user)
        return signed_url(profile.avatar, self.context.get("request")) if profile else None


class AuthorProfileSerializer(AuthorSerializer):
    bio = serializers.SerializerMethodField()
    creations = serializers.IntegerField(help_text="Public creations.")
    follower_count = serializers.IntegerField()
    following_count = serializers.IntegerField()
    is_following = serializers.BooleanField(help_text="I follow them.")

    def get_bio(self, user: User) -> str:
        profile = profile_of(user)
        return profile.bio if profile else ""


class FeedPhotoSerializer(serializers.Serializer[Any]):
    image = serializers.URLField(help_text="Signed.")
    thumbnail = serializers.URLField()
    aspect_ratio = serializers.FloatField(help_text="Width / height.")


class FeedMaterialSerializer(serializers.Serializer[Any]):
    """A material or tool the creation was made with (shared ones only)."""

    name = serializers.CharField()
    kind = serializers.ChoiceField(Item.Kind.choices)
    part_name = serializers.CharField(allow_null=True, help_text="Design used, if any.")
    quantity = serializers.IntegerField(allow_null=True, help_text="Null for tools.")
    thumbnail = serializers.URLField(allow_null=True)
    share_url = serializers.URLField(allow_null=True, help_text="Its own public page.")


class FeedItemSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    module = serializers.ChoiceField(Module.choices)
    name = serializers.CharField()
    description = serializers.CharField()
    tags = serializers.SerializerMethodField()
    sensitive = serializers.BooleanField(help_text="Blur until the viewer chooses to see it.")
    published_at = serializers.DateTimeField(
        allow_null=True, help_text="Null while still being made (a live session's draft)."
    )
    author = AuthorSerializer(source="owner")
    photos = serializers.SerializerMethodField()
    materials = serializers.SerializerMethodField(help_text="Materials first, then tools.")
    hidden_materials = serializers.SerializerMethodField(help_text="Private ones, not listed.")
    like_count = serializers.IntegerField()
    collect_count = serializers.IntegerField()
    liked = serializers.BooleanField(help_text="By me.")
    collected = serializers.BooleanField(help_text="By me.")
    share_url = serializers.SerializerMethodField()

    def _request(self) -> Any:
        return self.context.get("request")

    def get_tags(self, item: Item) -> list[str]:
        return sorted(tag.name for tag in item.tags.all())

    @extend_schema_field(FeedPhotoSerializer(many=True))
    def get_photos(self, item: Item) -> list[dict[str, Any]]:
        return [
            {
                "image": signed_url(photo.image, self._request()),
                "thumbnail": signed_url(photo.thumbnail or photo.image, self._request()),
                "aspect_ratio": photo.aspect_ratio,
            }
            for photo in item.photos.all()
        ]

    def _usages(self, item: Item) -> list[Usage]:
        return getattr(item, "active_usages", [])

    @extend_schema_field(FeedMaterialSerializer(many=True))
    def get_materials(self, item: Item) -> list[dict[str, Any]]:
        shown = [u for u in self._usages(item) if is_shared(u.material)]
        shown.sort(key=lambda u: u.material.kind == Item.Kind.DURABLE)  # tools last
        return [
            {
                "name": u.material.name,
                "kind": u.material.kind,
                "part_name": (u.part.name or None) if u.part else None,
                "quantity": u.quantity,
                "thumbnail": next(
                    (
                        signed_url(p.thumbnail or p.image, self._request())
                        for p in u.material.photos.all()
                    ),
                    None,
                ),
                "share_url": share_url(u.material, self._request()),
            }
            for u in shown
        ]

    def get_hidden_materials(self, item: Item) -> int:
        return sum(1 for u in self._usages(item) if not is_shared(u.material))

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_share_url(self, item: Item) -> str | None:
        return share_url(item, self._request())


class ReactionsSerializer(serializers.Serializer[Item]):
    like_count = serializers.IntegerField()
    collect_count = serializers.IntegerField()
    liked = serializers.BooleanField()
    collected = serializers.BooleanField()


class ReportSerializer(serializers.Serializer[Any]):
    reason = serializers.ChoiceField(Report.Reason.choices)
    note = serializers.CharField(required=False, allow_blank=True, max_length=1000)
