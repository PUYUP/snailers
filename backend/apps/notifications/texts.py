"""The sentence for each notification: shown in the inbox and as the push message."""

from apps.feed.models import Sticker
from apps.notifications.models import Notification


def actor_name(notification: Notification) -> str:
    if notification.actor is None:
        return "Someone"
    return notification.actor.name or "A collector"


def sentence(notification: Notification) -> str:
    who = actor_name(notification)
    what = f"“{notification.item.name}”" if notification.item else "your creation"
    match notification.type:
        case Notification.Type.LIKED:
            return f"{who} liked {what}"
        case Notification.Type.COLLECTED:
            return f"{who} collected {what}"
        case Notification.Type.STICKERED:
            words = dict(Sticker.Kind.choices).get(notification.payload.get("sticker") or "")
            return f"{who} stuck “{words}” on {what}" if words else f"{who} put a sticker on {what}"
        case Notification.Type.FOLLOWED:
            return f"{who} started following you"
        case Notification.Type.TAKEN_DOWN:
            reason = notification.payload.get("reason") or ""
            removed = f"{what} was removed from public view by a moderator"
            return f"{removed}: {reason}" if reason else removed
        case Notification.Type.FOLLOWING_PUBLISHED:
            return f"{who} shared {what}"
        case Notification.Type.FOLLOWING_WENT_LIVE:
            return f"{who} is live: {what}"
    return "Something happened"
