import re
from typing import Any

from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.core.media import signed_url
from apps.feed.web import page_url
from apps.modules.clients import hobby_of
from apps.users.handles import is_reserved
from apps.users.models import HANDLE_PATTERN, Profile, User, WhoComments


class UserSerializer(serializers.ModelSerializer[User]):
    has_password = serializers.SerializerMethodField(
        help_text="False for an account made with Google that never set one."
    )

    class Meta:
        model = User
        fields = ("id", "email", "name", "date_joined", "has_password")
        read_only_fields = ("id", "email", "date_joined")

    def get_has_password(self, user: User) -> bool:
        return user.has_usable_password()


class ProfileSerializer(serializers.Serializer[Profile]):
    """The public face of the signed-in user (`name` is the user's; the rest the profile's)."""

    handle = serializers.CharField(
        allow_null=True,
        required=False,
        max_length=30,
        help_text="@handle without the @: 3-30 of a-z, 0-9, _ and . (not at the ends).",
    )
    name = serializers.CharField(
        source="user.name", required=False, allow_blank=True, max_length=150
    )
    bio = serializers.CharField(required=False, allow_blank=True, max_length=160)
    avatar = serializers.SerializerMethodField(help_text="Signed URL, or null.")
    web_page = serializers.BooleanField(
        required=False,
        help_text="My page in this app's hobby (X-Snailog-App) is on the web, for anyone "
        "with its link.",
    )
    web_url = serializers.SerializerMethodField(
        help_text="Its link, once it's on; null without a handle."
    )
    who_comments = serializers.ChoiceField(
        WhoComments.choices,
        required=False,
        help_text="On what I share, unless I choose something else for one of them.",
    )

    def to_representation(self, instance: Profile) -> dict[str, Any]:
        instance.web_page = self._hobby in instance.web_pages  # type: ignore[attr-defined]
        return super().to_representation(instance)

    @property
    def _hobby(self) -> str:
        return hobby_of(self.context.get("request"))

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_web_url(self, profile: Profile) -> str | None:
        return page_url(profile, self._hobby, self.context.get("request"))

    def get_avatar(self, profile: Profile) -> str | None:
        return signed_url(profile.avatar, self.context.get("request"))

    def validate_handle(self, value: str | None) -> str | None:
        if value is None:
            return None
        handle = value.strip().lstrip("@").lower()
        if not re.match(HANDLE_PATTERN, handle):
            raise serializers.ValidationError(
                _("Use 3-30 letters, digits, _ or . (starting and ending with a letter or digit).")
            )
        # Whoever has it already keeps it, and those who run snailog can be called so.
        mine = self.instance is not None and handle == self.instance.handle
        staff = self.instance is not None and self.instance.user.is_staff
        if is_reserved(handle) and not (mine or staff):
            raise serializers.ValidationError(_("That handle is reserved."))
        taken = Profile.objects.filter(handle=handle).exclude(
            pk=self.instance.pk if self.instance else None
        )
        if taken.exists():
            raise serializers.ValidationError(_("That handle is taken."))
        return handle

    def update(self, instance: Profile, validated_data: dict[str, Any]) -> Profile:
        if "user" in validated_data:
            instance.user.name = validated_data.pop("user")["name"]
            instance.user.save(update_fields=["name"])
        if (on := validated_data.pop("web_page", None)) is not None:
            others = [slug for slug in instance.web_pages if slug != self._hobby]
            instance.web_pages = [*others, self._hobby] if on else others
        for field, value in validated_data.items():
            setattr(instance, field, value)
        instance.save()
        return instance


class AvatarSerializer(serializers.Serializer[Any]):
    photo = serializers.CharField(
        help_text="Of an upload that's done, a square one: what `uploads/` called `photo`."
    )
