from typing import Any, cast

from django.contrib import admin, messages
from django.db.models import QuerySet
from django.http import HttpRequest
from django.utils import timezone

from apps.collection import services
from apps.feed.models import Report
from apps.users.models import User


@admin.register(Report)
class ReportAdmin(admin.ModelAdmin):
    """Moderation queue. "Take down" removes the creation from everything public."""

    list_display = ("item", "reason", "user", "created_at", "resolved_at")
    list_filter = ("reason", ("resolved_at", admin.EmptyFieldListFilter))
    search_fields = ("item__name", "note")
    readonly_fields = ("item", "user", "reason", "note", "created_at")
    actions = ("take_down", "dismiss")

    def has_add_permission(self, request: HttpRequest, obj: Any = None) -> bool:
        return False

    @admin.action(description="Take down the reported creations")
    def take_down(self, request: HttpRequest, reports: QuerySet[Report]) -> None:
        for report in reports.select_related("item"):
            services.take_down(report.item, cast(User, request.user), reason=report.reason)
        reports.update(resolved_at=timezone.now())
        messages.success(request, "Taken down.")

    @admin.action(description="Dismiss (nothing wrong)")
    def dismiss(self, request: HttpRequest, reports: QuerySet[Report]) -> None:
        reports.update(resolved_at=timezone.now())
