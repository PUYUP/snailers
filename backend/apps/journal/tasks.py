from celery import shared_task

from apps.journal import services


@shared_task
def forget_old_names() -> None:
    services.forget_old_names()


@shared_task
def empty_bins() -> None:
    services.empty_bins()
