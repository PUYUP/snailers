"""The sentence for each notification: shown in the inbox and as the push message."""

from django.utils.translation import gettext as _

from apps.collection.models import Item
from apps.feed.models import Sticker
from apps.journal.showing import UNNAMED
from apps.notifications.models import Notification


def actor_name(notification: Notification) -> str:
    if notification.actor is None:
        return _("Someone")
    return notification.actor.name or _("A collector")


def is_page(notification: Notification) -> bool:
    """About a page of a digital journal."""
    return notification.item is not None and notification.item.kind == Item.Kind.PAGE


def sentence(notification: Notification) -> str:
    who = actor_name(notification)
    what = f"“{notification.item.name}”" if notification.item else _("your creation")
    if is_page(notification) and notification.item and notification.item.name == UNNAMED:
        # A page of a digital journal nobody wrote anything about.
        what = _("a journal page")
    match notification.type:
        case Notification.Type.LIKED:
            return _("%(who)s liked %(what)s") % {"who": who, "what": what}
        case Notification.Type.COLLECTED:
            return _("%(who)s collected %(what)s") % {"who": who, "what": what}
        case Notification.Type.STICKERED:
            words = dict(Sticker.Kind.choices).get(notification.payload.get("sticker") or "")
            words = _(words) if words else None
            return (
                _("%(who)s stuck “%(words)s” on %(what)s")
                % {"who": who, "words": words, "what": what}
                if words
                else _("%(who)s put a sticker on %(what)s") % {"who": who, "what": what}
            )
        case Notification.Type.FOLLOWED:
            return _("%(who)s started following you") % {"who": who}
        case Notification.Type.TAKEN_DOWN:
            reason = notification.payload.get("reason") or ""
            removed = _("%(what)s was removed from public view by a moderator") % {"what": what}
            return f"{removed}: {reason}" if reason else removed
        case Notification.Type.FOLLOWING_PUBLISHED:
            return _("%(who)s shared %(what)s") % {"who": who, "what": what}
        case Notification.Type.FOLLOWING_WENT_LIVE:
            return _("%(who)s is live: %(what)s") % {"who": who, "what": what}
        case Notification.Type.REMINDED_LIVE:
            return _("%(who)s starts now: %(what)s") % {"who": who, "what": what}
        case Notification.Type.DISCOVERED_LIVE:
            return _("A page is coming together, live: %(what)s by %(who)s") % {
                "what": what,
                "who": who,
            }
        case Notification.Type.FOLLOWING_PLANNED_LIVE:
            return _("%(who)s plans to go live: %(planned)s") % {
                "who": who,
                "planned": _planned(notification),
            }
        case Notification.Type.PLANNED_LIVE_OFF:
            return _("%(who)s called off %(planned)s") % {
                "who": who,
                "planned": _planned(notification),
            }
        case Notification.Type.PLANNED_LIVE_SOON:
            waiting = notification.payload.get("waiting") or 0
            soon = _("Almost time to go live: %(planned)s") % {"planned": _planned(notification)}
            if not waiting:
                return soon
            if waiting == 1:
                return soon + ". " + _("Someone is waiting")
            return soon + ". " + _("%(waiting)s people are waiting") % {"waiting": waiting}
    return _("Something happened")


def _planned(notification: Notification) -> str:
    return f"“{notification.payload.get('name', '')}”"


def headline(notification: Notification) -> tuple[str, str]:
    """Title and text on the phone's lock screen."""
    who = actor_name(notification)
    name = notification.item.name if notification.item else ""
    match notification.type:
        case Notification.Type.FOLLOWING_WENT_LIVE:
            return _("%(who)s is live") % {"who": who}, name
        case Notification.Type.REMINDED_LIVE:
            return _("%(who)s starts now") % {"who": who}, name
        case Notification.Type.DISCOVERED_LIVE:
            return _("A page is coming together, live"), _("%(name)s by %(who)s") % {
                "name": name,
                "who": who,
            }
    return "snailog", sentence(notification)
