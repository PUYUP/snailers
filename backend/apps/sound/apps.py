from django.apps import AppConfig


class SoundConfig(AppConfig):
    name = "apps.sound"
    verbose_name = "Sound"

    def ready(self) -> None:
        from apps.sound import signals  # noqa: F401 (connects the receivers)
