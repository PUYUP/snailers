import uuid
from typing import Any

from celery import shared_task
from django.utils import translation
from django.utils.translation import gettext as _

from apps.notifications import push, services
from apps.notifications.models import Device
from apps.sound import handovers

GOOD_FOR = 5 * 60  # seconds: by then they opened the app there themselves


@shared_task
def forget_handovers() -> None:
    handovers.forget()


@shared_task(ignore_result=True)
def ask_other_phones(user_id: str, but: str, title: str) -> int:
    """One of their phones needs another to listen: a word on the others, so nobody has to look
    for the app there. `but`: the token of the phone that asks."""
    if not push.is_configured():
        return 0
    messages: list[tuple[Device, dict[str, Any]]] = []
    for phone in Device.objects.filter(user_id=uuid.UUID(user_id)).exclude(token=but):
        with translation.override(phone.language):
            asks = _("Use this phone as the microphone?")
            why = _("You're at your journal on another phone. Tap to record its sound from here.")
        message = {
            "title": asks,
            "body": f"{title}: {why}" if title else why,
            "data": {"type": "microphone", "module": phone.app},
            "ttl": GOOD_FOR,
            "tag": "microphone",
            "channel": push.MOMENTS,
        }
        messages.append((phone, message))
    return services.deliver(messages)
