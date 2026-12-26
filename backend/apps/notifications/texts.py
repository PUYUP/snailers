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
        case Notification.Type.REMINDED_LIVE:
            return f"{who} starts now: {what}"
        case Notification.Type.DISCOVERED_LIVE:
            return f"A page is coming together, live: {what} by {who}"
        case Notification.Type.FOLLOWING_PLANNED_LIVE:
            return f"{who} plans to go live: {_planned(notification)}"
        case Notification.Type.PLANNED_LIVE_OFF:
            return f"{who} called off {_planned(notification)}"
        case Notification.Type.PLANNED_LIVE_SOON:
            waiting = notification.payload.get("waiting") or 0
            people = "someone is" if waiting == 1 else f"{waiting} people are"
            soon = f"Almost time to go live: {_planned(notification)}"
            return f"{soon}. {people.capitalize()} waiting" if waiting else soon
    return "Something happened"


def _planned(notification: Notification) -> str:
    return f"“{notification.payload.get('name', '')}”"


def headline(notification: Notification) -> tuple[str, str]:
    """Title and text on the phone's lock screen."""
    who = actor_name(notification)
    name = notification.item.name if notification.item else ""
    match notification.type:
        case Notification.Type.FOLLOWING_WENT_LIVE:
            return f"{who} is live", name
        case Notification.Type.REMINDED_LIVE:
            return f"{who} starts now", name
        case Notification.Type.DISCOVERED_LIVE:
            return "A page is coming together, live", f"{name} by {who}"
    return "snailog", sentence(notification)
