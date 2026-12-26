"""What comes with snailog PRO, and who has it.

Until it's on sale (`PRO_ON_SALE`) nobody is held to the free plan: there would be no way
to get more.
"""

from django.conf import settings
from django.utils import timezone

from apps.pro.models import Membership
from apps.users.models import User

FREE_VIDEOS, PRO_VIDEOS = 2, 30  # a month


def on_sale() -> bool:
    return bool(settings.PRO_ON_SALE)


def is_member(user: User) -> bool:
    return on_sale() and Membership.objects.filter(user=user, until__gt=timezone.now()).exists()


def has_everything(user: User) -> bool:
    return not on_sale() or is_member(user)


def videos_a_month(user: User) -> int | None:
    """None: as many as they like."""
    if not on_sale():
        return None
    return PRO_VIDEOS if is_member(user) else FREE_VIDEOS
