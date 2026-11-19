import uuid

from django.db import models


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
