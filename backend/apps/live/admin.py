from django.contrib import admin

from apps.live.models import PlannedLive


@admin.register(PlannedLive)
class PlannedLiveAdmin(admin.ModelAdmin):
    list_display = ("name", "owner", "module", "starts_at", "session")
    list_filter = ("module",)
    search_fields = ("name",)
    raw_id_fields = ("owner", "session")
