import uuid

from django.db import models
from taggit.models import GenericUUIDTaggedItemBase, TaggedItemBase


class TimeStampedModel(models.Model):
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        abstract = True


class PublicModel(TimeStampedModel):
    """
    Base for API-exposed entities.

    UUIDv7 primary keys are time-ordered (B-tree friendly, unlike UUIDv4), non-enumerable,
    and safe to generate client-side or across shards.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)

    class Meta:
        abstract = True


class UUIDTaggedItem(GenericUUIDTaggedItemBase, TaggedItemBase):
    """
    django-taggit link table for any model with a UUID primary key (taggit's default
    assumes integer ids). Tag a model with:

        tags = TaggableManager(through=UUIDTaggedItem, blank=True)

    Tags themselves are taggit's shared `Tag` rows; who owns a tag is decided by the
    tagged objects, so always filter through them (e.g. items of the current user).
    """

    class Meta:
        verbose_name = "tagged item"
        indexes = [models.Index(fields=["content_type", "object_id"])]
