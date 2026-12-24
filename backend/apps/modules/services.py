"""Which hobbies exist and which are open."""

from apps.modules.registry import MODULES, ModuleInfo


def all_modules() -> tuple[ModuleInfo, ...]:
    return MODULES
