import logging

from celery import shared_task

from apps.notifications import push, texts
from apps.notifications.models import Device, Notification

logger = logging.getLogger(__name__)


def _handle(notification: Notification) -> str:
    profile = getattr(notification.actor, "profile", None) if notification.actor else None
    return (profile.handle or "") if profile else ""


@shared_task(ignore_result=True)
def send_push(notification_ids: list[str]) -> int:
    """Push these notifications to their recipients' devices; returns messages sent."""
    if not push.is_configured():
        return 0
    notifications = Notification.objects.filter(
        pk__in=notification_ids, read_at__isnull=True
    ).select_related("actor", "actor__profile", "item")
    sent = 0
    for notification in notifications:
        data = {
            "notification_id": str(notification.pk),
            "type": notification.type,
            "module": notification.module or "",
            "item_id": str(notification.item_id or ""),
            "live_session_id": str(notification.live_session_id or ""),
            "actor_handle": _handle(notification),
        }
        for device in Device.objects.filter(user_id=notification.recipient_id):
            try:
                push.send(
                    device.token, title="snailog", body=texts.sentence(notification), data=data
                )
                sent += 1
            except push.TokenGone:
                device.delete()
            except OSError:  # network trouble: this one is lost, the inbox still has it
                logger.warning("push failed", exc_info=True)
    return sent
