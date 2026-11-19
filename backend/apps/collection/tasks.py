import logging

from celery import shared_task

from apps.collection import services

logger = logging.getLogger(__name__)


@shared_task
def check_stock() -> int:
    """Daily (CELERY_BEAT_SCHEDULE): repair stock caches that drifted from the ledger.
    Drift means something wrote to the database outside `services`; investigate."""
    mismatches = services.check_stock(fix=True)
    for mismatch in mismatches:
        logger.error("stock cache drifted from ledger; repaired", extra=mismatch)
    return len(mismatches)
