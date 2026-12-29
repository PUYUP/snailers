from celery import shared_task
from django.core.management import call_command


@shared_task
def clear_sessions() -> None:
    """Django only skips the ones that ended; nobody else throws them away."""
    call_command("clearsessions")
