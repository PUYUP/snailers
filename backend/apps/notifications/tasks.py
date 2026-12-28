import logging

from celery import shared_task
from django.conf import settings
from django.utils import translation

from apps.core.media import signed_url
from apps.live.models import LiveSession
from apps.notifications import discovery, push, services, texts
from apps.notifications.models import Notification

logger = logging.getLogger(__name__)


def _handle(notification: Notification) -> str:
    profile = getattr(notification.actor, "profile", None) if notification.actor else None
    return (profile.handle or "") if profile else ""


LIVE_TTL = 60 * 60  # "is live" on a phone that was off till tomorrow helps nobody


def _picture(session: LiveSession | None) -> str | None:
    """The latest photo; none of a sensitive one, and none that phones couldn't fetch."""
    if session is None or session.creation.sensitive or not settings.PUBLIC_BASE_URL:
        return None
    latest = session.updates.exclude(image="").last()
    path = signed_url(latest.thumbnail or latest.image) if latest else None
    return f"{settings.PUBLIC_BASE_URL.rstrip('/')}{path}" if path else None


@shared_task(ignore_result=True)
def offer_live(session_id: str) -> int:
    """Tell people who follow (almost) nobody yet; returns how many."""
    return discovery.offer(session_id)


@shared_task(ignore_result=True)
def send_push(notification_ids: list[str]) -> int:
    """Push these notifications to their recipients' devices; returns messages sent."""
    if not push.is_configured():
        return 0
    notifications = Notification.objects.filter(
        pk__in=notification_ids, read_at__isnull=True
    ).select_related("actor", "actor__profile", "item", "live_session")
    sent = 0
    for notification in services.wanted_on_phones(notifications):
        live = notification.type in services.LIVE_NOW
        if live and notification.live_session and not notification.live_session.is_live:
            continue  # over before we got to it
        data = {
            "notification_id": str(notification.pk),
            "type": notification.type,
            "module": notification.module or "",
            "item_id": str(notification.item_id or ""),
            "item_page": "1" if texts.is_page(notification) else "",
            "live_session_id": str(notification.live_session_id or ""),
            "actor_handle": _handle(notification),
        }
        for device in services.devices_for(notification):
            with translation.override(device.language):
                title, body = texts.headline(notification)
            try:
                push.send(
                    device.token,
                    title=title,
                    body=body,
                    data=data,
                    image=_picture(notification.live_session) if live else None,
                    ttl=LIVE_TTL if live else None,
                )
                sent += 1
            except push.TokenGone:
                device.delete()
            except OSError:  # network trouble: this one is lost, the inbox still has it
                logger.warning("push failed", exc_info=True)
    return sent
