import datetime as dt
import uuid

from celery import shared_task
from django.utils import timezone

from apps.pro import store
from apps.pro.models import Membership

_AGAIN = {
    "autoretry_for": (OSError,),
    "retry_backoff": 30,
    "retry_backoff_max": 3600,
    "max_retries": 8,
}


@shared_task(**_AGAIN)
def sync(user_id: str) -> None:
    store.sync(uuid.UUID(user_id))


@shared_task(**_AGAIN)
def forget(user_id: str) -> None:
    store.forget(uuid.UUID(user_id))


@shared_task
def check_ended() -> None:
    """Ask again about who should have been renewed by now, in case we weren't told."""
    if not store.is_configured():
        return
    now = timezone.now()
    ended = Membership.objects.filter(
        renews=True, until__lt=now, until__gt=now - dt.timedelta(days=40)
    )
    for user_id in ended.values_list("pk", flat=True):
        sync.delay(str(user_id))
