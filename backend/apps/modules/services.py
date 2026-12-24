"""Which modules a user sees, and hiding or showing one."""

from apps.modules.models import HiddenModule
from apps.modules.registry import MODULES, ModuleInfo
from apps.users.models import User


def for_user(user: User) -> list[tuple[ModuleInfo, bool]]:
    """Every module in home-screen order, with whether this user hid it."""
    hidden = set(HiddenModule.objects.filter(user=user).values_list("module", flat=True))
    return [(module, module.slug in hidden) for module in MODULES]


def set_hidden(user: User, module: ModuleInfo, *, hidden: bool) -> None:
    if hidden:
        HiddenModule.objects.get_or_create(user=user, module=module.slug)
    else:
        HiddenModule.objects.filter(user=user, module=module.slug).delete()
