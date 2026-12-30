from django.apps import AppConfig


class VideoConfig(AppConfig):
    name = "apps.video"
    verbose_name = "Video"

    def ready(self) -> None:
        from apps.video import signals  # noqa: F401 (connects the receivers)
