import re
from typing import Any

from rest_framework import serializers

from apps.core.media import signed_url
from apps.users.models import HANDLE_PATTERN, RESERVED_HANDLES, Profile, User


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

    def get_avatar(self, profile: Profile) -> str | None:
        return signed_url(profile.avatar, self.context.get("request"))

    def validate_handle(self, value: str | None) -> str | None:
        if value is None:
            return None
        handle = value.strip().lstrip("@").lower()
        if not re.match(HANDLE_PATTERN, handle):
            raise serializers.ValidationError(
                "Use 3-30 letters, digits, _ or . (starting and ending with a letter or digit)."
            )
        if handle in RESERVED_HANDLES:
            raise serializers.ValidationError("That handle is reserved.")
        taken = Profile.objects.filter(handle=handle).exclude(
            pk=self.instance.pk if self.instance else None
        )
        if taken.exists():
            raise serializers.ValidationError("That handle is taken.")
        return handle

    def update(self, instance: Profile, validated_data: dict[str, Any]) -> Profile:
        if "user" in validated_data:
            instance.user.name = validated_data.pop("user")["name"]
            instance.user.save(update_fields=["name"])
        for field, value in validated_data.items():
            setattr(instance, field, value)
        instance.save()
        return instance


class AvatarSerializer(serializers.Serializer[Any]):
    photo = serializers.CharField(
        help_text="Of an upload that's done, a square one: what `uploads/` called `photo`."
    )
