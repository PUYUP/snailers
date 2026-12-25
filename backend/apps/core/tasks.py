import logging
from typing import Any

from celery import shared_task

from apps.core import backups
from apps.core.mail import deserialize_message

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
    logger.info("email sent", extra={"to": data["to"], "subject": data["subject"]})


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
