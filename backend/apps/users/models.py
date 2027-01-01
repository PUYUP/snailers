import uuid
from typing import ClassVar

from django.contrib.auth.models import AbstractBaseUser, PermissionsMixin
from django.db import models
from django.db.models.functions import Lower
from django.utils import timezone

from apps.users.managers import UserManager


class User(AbstractBaseUser, PermissionsMixin):
    """Email-only user. Profile data belongs in separate models, not here."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    email = models.EmailField(unique=True)
    name = models.CharField(max_length=150, blank=True)
    is_active = models.BooleanField(default=True)
    is_staff = models.BooleanField(default=False)
    date_joined = models.DateTimeField(default=timezone.now)

    objects: ClassVar[UserManager] = UserManager()

    USERNAME_FIELD = "email"
    EMAIL_FIELD = "email"
    REQUIRED_FIELDS: ClassVar[list[str]] = []

    class Meta:
        constraints = [
            models.UniqueConstraint(Lower("email"), name="users_user_email_ci_unique"),
        ]

    def __str__(self) -> str:
        return self.email


HANDLE_PATTERN = r"^[a-z0-9](?:[a-z0-9_.]{1,28}[a-z0-9])$"


class WhoComments(models.TextChoices):
    """Who may comment on what someone shares."""

    EVERYONE = "everyone"
    FOLLOWERS = "followers"  # of the maker
    FOLLOWING = "following"  # those the maker follows
    NOBODY = "nobody"


class Profile(models.Model):
    """What others see of a user. Never the email."""

    user = models.OneToOneField(
        User, on_delete=models.CASCADE, primary_key=True, related_name="profile"
    )
    # Lowercase, 3-30 of a-z 0-9 _ . (not at the ends). Null until the user picks one.
    handle = models.CharField(max_length=30, unique=True, null=True, blank=True)
    bio = models.CharField(max_length=160, blank=True)
    avatar = models.ImageField(upload_to="avatars/", blank=True)
    # The hobbies (module slugs) whose page is on the web, for anyone with its link.
    web_pages = models.JSONField(default=list, blank=True)
    # On what they share, unless they choose otherwise there (`Item.who_comments`).
    who_comments = models.CharField(
        max_length=16,
        choices=WhoComments.choices,
        default=WhoComments.EVERYONE,
        db_default=WhoComments.EVERYONE,
    )
    # Where they are (two letters) and what they speak, as their phone tells: `places`. Only to
    # choose what they see first; nobody else is told.
    country = models.CharField(max_length=2, blank=True, default="", db_default="")
    language = models.CharField(max_length=8, blank=True, default="", db_default="")
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self) -> str:
        return f"@{self.handle}" if self.handle else str(self.user)

    @classmethod
    def of(cls, user: User) -> Profile:
        return cls.objects.get_or_create(user=user)[0]
