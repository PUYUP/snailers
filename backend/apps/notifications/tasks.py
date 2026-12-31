from typing import Any

from celery import shared_task
from django.conf import settings
from django.utils import translation

from apps.core.media import signed_url
from apps.live.models import LiveSession
from apps.notifications import discovery, push, reminders, services, texts, writing
from apps.notifications.models import Device, Notification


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
def remind() -> int:
    """Our own word to those for whom it's evening; returns how many."""
    return reminders.remind()


@shared_task(ignore_result=True)
def time_to_write() -> int:
    """At the hour each chose themselves; returns how many are told."""
    return writing.tell()


@shared_task(ignore_result=True)
def send_time_to_write(ids: list[int]) -> int:
    return writing.send(ids) if push.is_configured() else 0


@shared_task(ignore_result=True)
def send_push(notification_ids: list[str]) -> int:
    """Push these notifications to their recipients' devices; returns messages sent."""
    if not push.is_configured():
        return 0
    notifications = Notification.objects.filter(
        pk__in=notification_ids, read_at__isnull=True
    ).select_related("actor", "actor__profile", "item", "live_session__creation", "comment")
    messages: list[tuple[Device, dict[str, Any]]] = []
    pictures: dict[Any, str | None] = {}  # of the sessions: the same one for all who follow
    for notification, device in services.with_devices(services.wanted_on_phones(notifications)):
        session = notification.live_session
        live = notification.type in services.LIVE_NOW
        if live and session and not session.is_live:
            continue  # over before we got to it
        if live and notification.live_session_id not in pictures:
            pictures[notification.live_session_id] = _picture(session)
        with translation.override(device.language):
            title, body = texts.headline(notification)
        message = {
            "title": title,
            "body": body,
            "data": {
                "notification_id": str(notification.pk),
                "type": notification.type,
                "module": notification.module or "",
                "item_id": str(notification.item_id or ""),
                "item_page": "1" if texts.is_page(notification) else "",
                "live_session_id": str(notification.live_session_id or ""),
                "comment_id": str(notification.comment_id or ""),
                "actor_handle": _handle(notification),
                "month": notification.payload.get("month") or "",
                "tag": notification.payload.get("tag") or "",
            },
            "image": pictures[notification.live_session_id] if live else None,
            "ttl": LIVE_TTL if live else None,
            # A creation many people talk about takes one line on the phone, not fifty.
            "tag": f"commented-{notification.item_id}"
            if notification.type == Notification.Type.COMMENTED
            else None,
            "channel": services.CHANNEL.get(notification.type, push.NEWS),
        }
        messages.append((device, message))
    return services.deliver(messages)
