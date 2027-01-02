"""The sentence for each notification: shown in the inbox and as the push message."""

import datetime as dt

from django.utils.dates import MONTHS
from django.utils.translation import get_language, gettext_noop
from django.utils.translation import gettext as _

from apps.collection.models import Item
from apps.feed.models import Report, Sticker
from apps.journal.showing import UNNAMED
from apps.notifications.models import Notification

# Why something was taken down, as the app calls it where people report. Something else than
# these (written in the admin) is told as it is.
REASONS = {
    str(Report.Reason.UNMARKED_SENSITIVE): gettext_noop("Sensitive, but not marked as such"),
    str(Report.Reason.SPAM): gettext_noop("Spam or advertising"),
    str(Report.Reason.HARASSMENT): gettext_noop("Harassment or hate"),
    str(Report.Reason.STOLEN): gettext_noop("Someone else's work"),
    str(Report.Reason.IMPERSONATION): gettext_noop("Pretends to be someone else"),
    str(Report.Reason.CHILD_SAFETY): gettext_noop("Harms or endangers a child"),
    str(Report.Reason.OTHER): gettext_noop("Something else"),
}


def actor_name(notification: Notification) -> str:
    if notification.actor is None:
        return _("Someone")
    return notification.actor.name or _("A collector")


MOST_WORDS = 160  # characters of a comment
A_PHOTO = "📷"


def words_of(notification: Notification) -> str:
    """What was said, in one line; it can have been a photo and no word."""
    said = " ".join(notification.comment.text.split()) if notification.comment else ""
    if len(said) > MOST_WORDS:
        said = said[: MOST_WORDS - 1].rstrip() + "…"
    return said or A_PHOTO


def is_page(notification: Notification) -> bool:
    """About a page of a digital journal."""
    return notification.item is not None and notification.item.kind == Item.Kind.PAGE


def _what(notification: Notification) -> str:
    if notification.item is None:
        return _("your creation")
    if is_page(notification) and notification.item.name == UNNAMED:
        # A page of a digital journal nobody wrote anything about.
        return _("a journal page")
    return f"“{notification.item.name}”"


def sentence(notification: Notification) -> str:
    who, what = actor_name(notification), _what(notification)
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
        case (
            Notification.Type.COMMENTED
            | Notification.Type.REPLIED
            | Notification.Type.MENTIONED
            | Notification.Type.COMMENT_LIKED
        ):
            words = words_of(notification)
            words = words if words == A_PHOTO else f"“{words}”"
            return f"{_about_words(notification, who, what)}: {words}"
        case Notification.Type.FOLLOWED:
            return _("%(who)s started following you") % {"who": who}
        case Notification.Type.TAKEN_DOWN:
            reason = notification.payload.get("reason") or ""
            reason = _(REASONS[reason]) if REASONS.get(reason) else reason
            removed = _("%(what)s was removed from public view by a moderator") % {"what": what}
            if notification.comment_id:
                removed = _("Your comment on %(what)s was removed by a moderator") % {"what": what}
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
        case Notification.Type.INVITED_LIVE:
            return _("%(who)s is live and invites you: %(what)s") % {
                "who": who,
                "what": what,
            }
        case Notification.Type.INVITED:
            return _("%(who)s lets you see %(what)s") % {"who": who, "what": what}
        case Notification.Type.ASKED_IN:
            return _("%(who)s would like to see %(what)s") % {"who": who, "what": what}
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
        case Notification.Type.MONTH_BOOK:
            return _("Your journal book of %(month)s is ready to look at") % {
                "month": _month(notification)
            }
        case Notification.Type.THIS_WEEK:
            return _("This week's challenge: %(title)s") % {"title": _title(notification)}
    return _("Something happened")


def _about_words(notification: Notification, who: str, what: str) -> str:
    """What someone did, with words."""
    match notification.type:
        case Notification.Type.COMMENTED:
            return _("%(who)s commented on %(what)s") % {"who": who, "what": what}
        case Notification.Type.REPLIED:
            return _("%(who)s replied to you") % {"who": who}
        case Notification.Type.MENTIONED:
            return _("%(who)s mentioned you") % {"who": who}
    return _("%(who)s liked your comment") % {"who": who}


def _planned(notification: Notification) -> str:
    return f"“{notification.payload.get('name', '')}”"


def _month(notification: Notification) -> str:
    return str(MONTHS[dt.date.fromisoformat(f"{notification.payload['month']}-01").month])


def _title(notification: Notification) -> str:
    titles: dict[str, str] = notification.payload["titles"]
    return titles.get(get_language() or "en") or titles["en"]


def time_to_write(there: dt.datetime) -> tuple[str, str]:
    """Another one each day; `there`: the time where they are."""
    words = [
        (_("Time for your journal"), _("One photo or one sentence is enough.")),
        (_("Logi kept a page free"), _("It's waiting for today's little things.")),
        (_("A few quiet minutes"), _("You, some washi and a blank page.")),
        (_("Five minutes, one page"), _("Not every page has to be pretty.")),
    ]
    if 4 <= there.hour < 11:
        words.append((_("Good morning"), _("What are you looking forward to today?")))
    elif there.hour >= 16 or there.hour < 4:
        words += [
            (_("How was your day?"), _("Your journal would love to hear about it.")),
            (_("What was nice today?"), _("Write it down before it slips away.")),
        ]
    return words[there.toordinal() % len(words)]


def headline(notification: Notification) -> tuple[str, str]:
    """Title and text on the phone's lock screen."""
    who = actor_name(notification)
    name = notification.item.name if notification.item else ""
    match notification.type:
        case (
            Notification.Type.COMMENTED
            | Notification.Type.REPLIED
            | Notification.Type.MENTIONED
            | Notification.Type.COMMENT_LIKED
        ):
            about = _about_words(notification, who, _what(notification))
            return about, words_of(notification)
        case Notification.Type.FOLLOWING_WENT_LIVE:
            return _("%(who)s is live") % {"who": who}, name
        case Notification.Type.REMINDED_LIVE:
            return _("%(who)s starts now") % {"who": who}, name
        case Notification.Type.INVITED_LIVE:
            return _("%(who)s is live and invites you") % {"who": who}, name
        case Notification.Type.ASKED_IN:
            return _("%(who)s would like to come in") % {"who": who}, name
        case Notification.Type.DISCOVERED_LIVE:
            return _("A page is coming together, live"), _("%(name)s by %(who)s") % {
                "name": name,
                "who": who,
            }
        case Notification.Type.THIS_WEEK:
            tag = notification.payload["tag"]
            return _("This week's challenge"), f"{_title(notification)} · #{tag}"
    return "snailog", sentence(notification)
