from typing import Any

from django.utils import timezone
from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.comments import services
from apps.comments.models import Comment
from apps.core.api.timed import ClientTimed
from apps.core.media import signed_url
from apps.feed.api.v1.serializers import AuthorSerializer
from apps.users.models import WhoComments


class CommentPhotoSerializer(serializers.Serializer[Any]):
    image = serializers.URLField(help_text="Signed.")
    thumbnail = serializers.URLField()
    aspect_ratio = serializers.FloatField(help_text="Width / height.")


class CommentSerializer(serializers.Serializer[Any]):
    """Something said about a creation, or a reply to that."""

    id = serializers.UUIDField()
    item_id = serializers.UUIDField()
    parent_id = serializers.UUIDField(
        allow_null=True, help_text="What it's a reply to; null for the creation itself."
    )
    author = serializers.SerializerMethodField()
    by_maker = serializers.SerializerMethodField(help_text="Whose creation it is said this.")
    mine = serializers.SerializerMethodField()
    text = serializers.CharField()
    mentions = serializers.ListField(
        child=serializers.CharField(), help_text="The @handles in the text that lead somewhere."
    )
    photos = serializers.SerializerMethodField()
    created_at = serializers.DateTimeField()
    edited_at = serializers.DateTimeField(allow_null=True)
    editable_until = serializers.SerializerMethodField(
        help_text="Of mine, as long as I can change it."
    )
    deleted = serializers.SerializerMethodField(
        help_text="Taken back: an empty place with replies under it."
    )
    hidden = serializers.SerializerMethodField(help_text="By me, the maker.")
    pinned = serializers.SerializerMethodField()
    like_count = serializers.IntegerField()
    liked = serializers.BooleanField(help_text="By me.")
    reply_count = serializers.IntegerField(help_text="Right under it.")

    def _mine(self, comment: Comment) -> bool:
        return comment.author_id == self.context["request"].user.pk

    @extend_schema_field(AuthorSerializer)
    def get_author(self, comment: Comment) -> dict[str, Any]:
        if comment.author is None:
            return {"handle": None, "name": _("Someone"), "avatar": None}
        return dict(AuthorSerializer(comment.author, context=self.context).data)

    def get_by_maker(self, comment: Any) -> bool:
        return comment.author_id is not None and comment.author_id == comment.maker

    def get_mine(self, comment: Comment) -> bool:
        return self._mine(comment)

    @extend_schema_field(CommentPhotoSerializer(many=True))
    def get_photos(self, comment: Comment) -> list[dict[str, Any]]:
        request = self.context.get("request")
        return [
            {
                "image": signed_url(photo.image, request),
                "thumbnail": signed_url(photo.thumbnail, request),
                "aspect_ratio": photo.aspect_ratio,
            }
            for photo in comment.photos.all()
        ]

    @extend_schema_field(serializers.DateTimeField(allow_null=True))
    def get_editable_until(self, comment: Comment) -> str | None:
        until = comment.created_at + services.EDIT_FOR
        if not self._mine(comment) or until <= timezone.now():
            return None
        return serializers.DateTimeField().to_representation(until)

    def get_deleted(self, comment: Comment) -> bool:
        return comment.deleted_at is not None

    def get_hidden(self, comment: Any) -> bool:
        return comment.hidden_at is not None and comment.maker == self.context["request"].user.pk

    def get_pinned(self, comment: Comment) -> bool:
        return comment.pinned_at is not None


class CommentThreadSerializer(serializers.Serializer[Any]):
    """One comment and what it's under; its replies are asked for with `parent`."""

    item_id = serializers.UUIDField()
    above = CommentSerializer(many=True, help_text="What it's a reply to, from the top.")
    comment = CommentSerializer()


class NewCommentSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(
        required=False, help_text="Chosen by the app: the same one twice is said once."
    )
    parent_id = serializers.UUIDField(
        source="parent", required=False, allow_null=True, help_text="What it's a reply to."
    )
    text = serializers.CharField(
        required=False,
        allow_blank=True,
        trim_whitespace=False,
        max_length=4 * services.LONGEST,
        help_text=f"At most {services.LONGEST} characters. Needed without a photo.",
    )
    photos = serializers.ListField(
        child=serializers.CharField(max_length=1000),
        required=False,
        max_length=services.MOST_PHOTOS,
        help_text="Of uploads that are done: what `uploads/` called `photo`.",
    )


class ChangeCommentSerializer(ClientTimed):
    text = serializers.CharField(
        allow_blank=True, trim_whitespace=False, max_length=4 * services.LONGEST
    )


class CommentLikesSerializer(serializers.Serializer[Any]):
    like_count = serializers.IntegerField()
    liked = serializers.BooleanField(help_text="By me.")


class WhoCommentsSerializer(serializers.Serializer[Any]):
    who_comments = serializers.ChoiceField(WhoComments.choices)
