from django.apps import AppConfig


class CoreConfig(AppConfig):
    name = "apps.core"
    label = "core"

    def ready(self) -> None:
        # allauth's JWT key loader references `cryptography.hazmat.primitives.serialization`
        # as an attribute without importing the submodule; make sure it is loaded.
        import cryptography.hazmat.primitives.serialization  # noqa: F401

        # Register drf-spectacular extensions (auth schemes etc.).
        from apps.core.api import schema  # noqa: F401
