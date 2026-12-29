"""
What people say about a creation or a page, and to each other about it.

A comment is on an item; a reply is under another comment, however deep that one is itself.
How many likes and replies there are isn't kept: it depends on who looks (`queries`). Only
`rank` is, by which the best ones come first.

What someone takes back is gone. As long as there are replies to it its place stays, empty
and nobody's.
"""

import uuid

from django.conf import settings
from django.contrib.postgres.fields import ArrayField
from django.db import models
from django.db.models import Q

from apps.collection.models import Item


class Comment(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="comments")
    # Null: they took it back, or left; there are replies to it.
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="comments",
    )
    # No index of its own: another one starts with it.
    parent = models.ForeignKey(
        "self",
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name="replies",
        db_index=False,
    )
    path = ArrayField(
        models.UUIDField(), default=list, blank=True, help_text="All it's under, from the top."
    )
    text = models.TextField(blank=True)
    mentions = ArrayField(
        models.CharField(max_length=30), default=list, blank=True, help_text="The @handles in it."
    )
    created_at = models.DateTimeField(auto_now_add=True)
    edited_at = models.DateTimeField(null=True, blank=True)
    deleted_at = models.DateTimeField(null=True, blank=True)
    # By the maker of the item: then only they and whoever wrote it see it.
    hidden_at = models.DateTimeField(null=True, blank=True)
    pinned_at = models.DateTimeField(null=True, blank=True)
    # By a moderator: nobody sees it.
    taken_down_at = models.DateTimeField(null=True, blank=True)
    covered = models.BooleanField(
        default=False, help_text="Something it's under is hidden or was taken down."
    )
    rank = models.BigIntegerField(default=0, help_text="Higher ones first.")

    class Meta:
        indexes = [
            models.Index(
                fields=["item", "-rank", "-id"],
                condition=Q(parent__isnull=True),
                name="comments_best_first",
            ),
            models.Index(
                fields=["item", "-created_at", "-id"],
                condition=Q(parent__isnull=True),
                name="comments_newest_first",
            ),
            models.Index(fields=["parent", "created_at", "id"], name="comments_replies"),
        ]

    def __str__(self) -> str:
        return self.text[:60] or f"Comment on {self.item_id}"


class CommentPhoto(models.Model):
    comment = models.ForeignKey(
        Comment, on_delete=models.CASCADE, related_name="photos", db_index=False
    )
    image = models.ImageField(upload_to="comments/")
    thumbnail = models.ImageField(upload_to="comments/")
    aspect_ratio = models.FloatField(default=1.0, help_text="Width / height.")
    position = models.PositiveSmallIntegerField(default=0)

    class Meta:
        ordering = ["position"]
        constraints = [
            models.UniqueConstraint(fields=["comment", "position"], name="comments_photo_place")
        ]

    def __str__(self) -> str:
        return f"Photo of {self.comment_id}"


class CommentLike(models.Model):
    # No index of its own: the constraint starts with it.
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    comment = models.ForeignKey(Comment, on_delete=models.CASCADE, related_name="likes")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["user", "comment"], name="comments_like_once")
        ]

    def __str__(self) -> str:
        return f"{self.user_id} likes {self.comment_id}"
