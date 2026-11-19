import logging
from typing import Any

from celery import shared_task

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
