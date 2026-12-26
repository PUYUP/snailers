from collections import Counter
from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.models import Item, ItemPhoto, Usage
from apps.collection.sharing import is_shared, share_url
from apps.core.media import signed_url
from apps.feed.models import Report, Sticker
from apps.modules.registry import Module
from apps.users.models import Profile, User

PHOTOS_IN_LISTS = 8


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


class SuggestedAuthorSerializer(AuthorSerializer):
    """A maker worth following, with a taste of what they make."""

    photos = serializers.SerializerMethodField(help_text="Newest creations: signed thumbnails.")
    creations = serializers.IntegerField(help_text="Public ones of the last 30 days.")
    lives = serializers.IntegerField(help_text="Times live in public, in the last 30 days.")

    @extend_schema_field(serializers.ListField(child=serializers.URLField()))
    def get_photos(self, user: User) -> list[str | None]:
        request = self.context.get("request")
        return [signed_url(photo.thumbnail or photo.image, request) for photo in self._taste(user)]

    def _taste(self, user: User) -> list[ItemPhoto]:
        return self.context["taste"].get(user.pk, [])


class FeedPhotoSerializer(serializers.Serializer[Any]):
    image = serializers.URLField(help_text="Signed.")
    thumbnail = serializers.URLField()
    aspect_ratio = serializers.FloatField(help_text="Width / height.")
    caption = serializers.CharField(help_text="The maker's words, or empty.")


class FeedMaterialSerializer(serializers.Serializer[Any]):
    """A material or tool the creation was made with (shared ones only)."""

    usage_id = serializers.UUIDField(help_text="This use of it, as in the item's history.")
    name = serializers.CharField()
    kind = serializers.ChoiceField(Item.Kind.choices)
    part_name = serializers.CharField(allow_null=True, help_text="Design used, if any.")
    quantity = serializers.IntegerField(allow_null=True, help_text="Null for tools.")
    thumbnail = serializers.URLField(allow_null=True)
    share_url = serializers.URLField(allow_null=True, help_text="Its own public page.")


class StickerSerializer(serializers.Serializer[Any]):
    sticker = serializers.ChoiceField(Sticker.Kind.choices)
    count = serializers.IntegerField()
    mine = serializers.BooleanField(help_text="I stuck one on too.")


class _StickersMixin(serializers.Serializer[Any]):
    stickers = serializers.SerializerMethodField(help_text="Those on it, most first.")

    @extend_schema_field(StickerSerializer(many=True))
    def get_stickers(self, item: Item) -> list[dict[str, Any]]:
        counts = Counter(getattr(item, "stuck", []))
        mine = set(getattr(item, "stuck_by_me", []))
        return [
            {"sticker": kind, "count": count, "mine": kind in mine}
            for kind, count in sorted(counts.items(), key=lambda one: (-one[1], one[0]))
        ]


class FeedItemSerializer(_StickersMixin):
    id = serializers.UUIDField()
    module = serializers.ChoiceField(Module.choices)
    name = serializers.CharField()
    description = serializers.CharField()
    tags = serializers.SerializerMethodField()
    sensitive = serializers.BooleanField(help_text="Blur until the viewer chooses to see it.")
    published_at = serializers.DateTimeField(
        allow_null=True, help_text="Null while still being made (a live session's draft)."
    )
    pack = serializers.CharField(help_text="The washi pack it wears; empty for the everyday one.")
    author = AuthorSerializer(source="owner")
    photos = serializers.SerializerMethodField(
        help_text="Cover first. Lists hold the first few; the creation itself has them all."
    )
    materials = serializers.SerializerMethodField(help_text="Materials first, then tools.")
    hidden_materials = serializers.SerializerMethodField(help_text="Private ones, not listed.")
    like_count = serializers.IntegerField()
    collect_count = serializers.IntegerField()
    liked = serializers.BooleanField(help_text="By me.")
    collected = serializers.BooleanField(help_text="By me.")
    share_url = serializers.SerializerMethodField()
    live_session_id = serializers.SerializerMethodField(
        help_text="The live session it was made in: its moments tell the story. Or null."
    )
    mine = serializers.SerializerMethodField()

    def _request(self) -> Any:
        return self.context.get("request")

    def _opened(self) -> bool:
        """On its own page, not in a list."""
        return getattr(self.context.get("view"), "action", None) == "retrieve"

    @extend_schema_field(serializers.UUIDField(allow_null=True))
    def get_live_session_id(self, item: Item) -> str | None:
        session = getattr(item, "live_session", None)
        return str(session.pk) if session else None

    def get_mine(self, item: Item) -> bool:
        request = self._request()
        return request is not None and item.owner_id == request.user.pk

    def _names(self, item: Item, material: Item) -> bool:
        """Private materials have no name, except for the maker on the creation's page."""
        return is_shared(material) or (self._opened() and self.get_mine(item))

    def get_tags(self, item: Item) -> list[str]:
        return sorted(tag.name for tag in item.tags.all())

    @extend_schema_field(FeedPhotoSerializer(many=True))
    def get_photos(self, item: Item) -> list[dict[str, Any]]:
        photos = list(item.photos.all())
        # A creation made live can have hundreds.
        if not self._opened():
            photos = photos[:PHOTOS_IN_LISTS]
        return [
            {
                "image": signed_url(photo.image, self._request()),
                "thumbnail": signed_url(photo.thumbnail or photo.image, self._request()),
                "aspect_ratio": photo.aspect_ratio,
                "caption": photo.caption,
            }
            for photo in photos
        ]

    def _usages(self, item: Item) -> list[Usage]:
        return getattr(item, "active_usages", [])

    @extend_schema_field(FeedMaterialSerializer(many=True))
    def get_materials(self, item: Item) -> list[dict[str, Any]]:
        shown = [u for u in self._usages(item) if self._names(item, u.material)]
        shown.sort(key=lambda u: u.material.kind == Item.Kind.DURABLE)  # tools last
        return [
            {
                "usage_id": u.pk,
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
        return sum(1 for u in self._usages(item) if not self._names(item, u.material))

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_share_url(self, item: Item) -> str | None:
        return share_url(item, self._request())


class ReactionsSerializer(_StickersMixin):
    like_count = serializers.IntegerField()
    collect_count = serializers.IntegerField()
    liked = serializers.BooleanField()
    collected = serializers.BooleanField()


class ReportSerializer(serializers.Serializer[Any]):
    reason = serializers.ChoiceField(Report.Reason.choices)
    note = serializers.CharField(required=False, allow_blank=True, max_length=1000)
