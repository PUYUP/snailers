import logging
from typing import Any

from celery import shared_task

from apps.core import backups
from apps.core.mail import deserialize_message
from apps.core.media import delete_files_now

logger = logging.getLogger(__name__)


@shared_task(
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=True,
    retry_backoff_max=600,
    retry_jitter=True,
    max_retries=8,
)
def send_email(self: Any, data: dict[str, Any], transport: str = "smtp") -> None:
    deserialize_message(data).send(using=transport)
    logger.info("email sent")  # not to whom, nor about what: a code can be in the subject


@shared_task(
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=30,
    retry_backoff_max=1800,
    retry_jitter=True,
    max_retries=8,
)
def delete_files(self: Any, names: list[str]) -> None:
    delete_files_now(names)


@shared_task(
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=60,
    retry_backoff_max=1800,
    max_retries=5,
    soft_time_limit=1740,
    time_limit=1800,
)
def back_up_database(self: Any) -> None:
    if backups.is_configured():
        backups.back_up()
