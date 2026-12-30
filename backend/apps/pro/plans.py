"""What comes with snailog PRO, and who has it.

Until it's on sale (`PRO_ON_SALE`) nobody is held to the free plan: there would be no way
to get more.
"""

import datetime as dt

from django.conf import settings
from django.db.models import Q
from django.utils import timezone

from apps.pro.models import Membership
from apps.users.models import User

FREE_VIDEOS, PRO_VIDEOS = 2, 30  # a month
FREE_SOUNDS = 2  # creations a month of which excerpts are shared (apps/sound/shares.py)
SOUND_HOURS = 500  # in the cloud, with PRO + Recording (apps/sound/cloud.py)
VIDEO_HOURS = 100  # the same (apps/video/cloud.py)
# A renewal reaches us a little after the old period has ended.
_RENEWING = dt.timedelta(hours=6)


def on_sale() -> bool:
    return bool(settings.PRO_ON_SALE)


def membership(user: User) -> Membership | None:
    """Theirs, while it lasts."""
    if not on_sale():
        return None
    now = timezone.now()
    lasting = Q(until__gt=now) | Q(renews=True, until__gt=now - _RENEWING)
    return Membership.objects.filter(lasting, user=user).first()


def is_member(user: User) -> bool:
    return membership(user) is not None


def sound_on_sale() -> bool:
    """Unlike the rest of PRO nobody has it as long as it isn't: it's room that costs money."""
    return on_sale() and bool(settings.SOUND_ON_SALE)


def keeps_sound(user: User) -> bool:
    """Whether they can put whole recordings in the cloud: PRO + Recording."""
    kept = membership(user)
    if kept is None or kept.sound_until is None:
        return False
    late = _RENEWING if kept.renews else dt.timedelta()
    return kept.sound_until > timezone.now() - late


def has_everything(user: User) -> bool:
    return not on_sale() or is_member(user)


def videos_a_month(user: User) -> int | None:
    """None: as many as they like."""
    if not on_sale():
        return None
    return PRO_VIDEOS if is_member(user) else FREE_VIDEOS


def sounds_a_month(user: User) -> int | None:
    """None: of as many creations as they like."""
    return None if has_everything(user) else FREE_SOUNDS
