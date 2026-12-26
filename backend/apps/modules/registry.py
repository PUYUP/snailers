"""
The hobbies snailog is made of. Each ships as its own app (snailog journal, snailog
catch, ...) on this one backend; underneath they share accounts, one inventory, one
activity stream and one set of notifications, each record tagged with the module it
belongs to (`Item.module`, ...).

The list lives in code: a module is code on both ends, so adding one is a release, not
a setting. Visuals (icon, colours, section names) belong to each app.
"""

from dataclasses import dataclass

from django.db import models


class Module(models.TextChoices):
    JOURNALING = "journaling", "Journaling"
    STOP_MOTION = "stop_motion", "Stop motion"
    SPOT_POST = "spot_post", "Spot post"  # messages sent and read only at one place
    BONSAI = "bonsai", "Bonsai"
    FISHING = "fishing", "Fishing"


class Status(models.TextChoices):
    AVAILABLE = "available"
    COMING_SOON = "coming_soon"  # on the home screen, but nothing can be made in it yet


@dataclass(frozen=True)
class ModuleInfo:
    slug: str
    name: str
    status: str
    path: str  # its part of the website: snailog.com/<path>/@handle
    android: str = ""  # its app's package on Google Play

    @property
    def is_available(self) -> bool:
        return self.status == Status.AVAILABLE


MODULES: tuple[ModuleInfo, ...] = (
    ModuleInfo(
        Module.JOURNALING,
        Module.JOURNALING.label,
        Status.AVAILABLE,
        "journal",
        "com.snailog.journal",
    ),
    ModuleInfo(Module.STOP_MOTION, Module.STOP_MOTION.label, Status.COMING_SOON, "stop-motion"),
    ModuleInfo(Module.SPOT_POST, Module.SPOT_POST.label, Status.COMING_SOON, "spot-post"),
    ModuleInfo(Module.BONSAI, Module.BONSAI.label, Status.COMING_SOON, "bonsai"),
    ModuleInfo(Module.FISHING, Module.FISHING.label, Status.COMING_SOON, "fishing"),
)
BY_SLUG = {module.slug: module for module in MODULES}
BY_PATH = {module.path: module for module in MODULES}
DEFAULT = Module.JOURNALING


def get(slug: str) -> ModuleInfo | None:
    return BY_SLUG.get(slug)
