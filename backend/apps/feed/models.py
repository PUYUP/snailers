"""
The public feed of creations and what people do with it: like, collect (save), hide,
report, follow, block. Reactions point at items; everything goes when either side is
deleted.
"""

from typing import Any

from django.conf import settings
from django.db import models

from apps.collection.models import Item
from apps.core.tags import normalize_tag


class _Reaction(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        abstract = True


class Like(_Reaction):
    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="likes")

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "item"], name="feed_like_once")]

    def __str__(self) -> str:
        return f"{self.user_id} likes {self.item_id}"


class Collect(_Reaction):
    """Saved into the user's collection of other people's creations."""

    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="collects")

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "item"], name="feed_collect_once")]

    def __str__(self) -> str:
        return f"{self.user_id} collected {self.item_id}"


class Sticker(_Reaction):
    """A few kind words stuck on a creation: a fixed set, so there's nothing to moderate.
    One of each per person."""

    class Kind(models.TextChoices):
        SO_COZY = "so_cozy", "So cozy!"
        LOVE_COLORS = "love_colors", "Love the colors"
        SO_NEAT = "so_neat", "So neat!"
        TEACH_ME = "teach_me", "Teach me!"
        TRYING_THIS = "trying_this", "Trying this!"
        MADE_MY_DAY = "made_my_day", "Made my day"

    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="stickers")
    kind = models.CharField(max_length=24, choices=Kind.choices)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["user", "item", "kind"], name="feed_sticker_once")
        ]

    def __str__(self) -> str:
        return f"{self.user_id} stuck {self.kind} on {self.item_id}"


class Hide(_Reaction):
    """Not shown to this user anymore (also the effect of reporting it)."""

    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="+")

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "item"], name="feed_hide_once")]

    def __str__(self) -> str:
        return f"{self.user_id} hid {self.item_id}"


class Report(_Reaction):
    """Something shared, or a person, flagged for moderators (their queue: Django admin)."""

    class Reason(models.TextChoices):
        UNMARKED_SENSITIVE = "unmarked_sensitive"  # adult content not marked sensitive
        SPAM = "spam"
        HARASSMENT = "harassment"
        STOLEN = "stolen"  # someone else's work
        IMPERSONATION = "impersonation"  # pretends to be someone else
        CHILD_SAFETY = "child_safety"  # first in the queue
        OTHER = "other"

    class Outcome(models.TextChoices):
        REMOVED = "removed"  # taken down, or the person suspended
        KEPT = "kept"  # nothing wrong with it

    item = models.ForeignKey(
        Item, on_delete=models.CASCADE, null=True, blank=True, related_name="reports"
    )
    person = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="reported",
        help_text="Who was reported, or whose item.",
    )
    # As it was called then: who reported it may not be allowed to see it anymore.
    subject = models.CharField(max_length=200)
    reason = models.CharField(max_length=24, choices=Reason.choices)
    note = models.TextField(blank=True)
    resolved_at = models.DateTimeField(null=True, blank=True)
    outcome = models.CharField(max_length=8, choices=Outcome.choices, blank=True)

    class Meta:
        indexes = [models.Index(fields=["user", "-created_at"])]

    def __str__(self) -> str:
        return f"{self.reason}: {self.subject}"


class Block(models.Model):
    """`blocker` no longer sees `blocked`'s creations, nor `blocked` theirs."""

    blocker = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="blocks"
    )
    blocked = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="blocked_by"
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["blocker", "blocked"], name="feed_block_once"),
            models.CheckConstraint(
                condition=~models.Q(blocker=models.F("blocked")), name="feed_block_not_self"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.blocker_id} blocked {self.blocked_id}"


class Follow(models.Model):
    """`follower` hears when `followed` publishes or goes live. Blocking ends it both ways."""

    follower = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="following"
    )
    followed = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="followers"
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["follower", "followed"], name="feed_follow_once"),
            models.CheckConstraint(
                condition=~models.Q(follower=models.F("followed")), name="feed_follow_not_self"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.follower_id} follows {self.followed_id}"


class TagFollow(models.Model):
    """A hashtag someone wants to see more of. By its name: it can be followed before anyone
    used it, and after everyone took it off."""

    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    name = models.CharField(max_length=100)  # as normalize_tag leaves it
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["user", "name"], name="feed_tag_follow_once")
        ]

    def __str__(self) -> str:
        return f"{self.user_id} follows #{self.name}"


class QuietTag(models.Model):
    """A hashtag moderators keep out of the busy ones and the search. What has it stays."""

    name = models.CharField(max_length=100, unique=True, help_text="Without the #.")
    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self) -> str:
        return f"#{self.name}"

    def save(self, *args: Any, **kwargs: Any) -> None:
        self.name = normalize_tag(self.name)
        super().save(*args, **kwargs)
