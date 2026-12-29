from django.contrib import admin

from apps.live.models import PlannedLive


@admin.register(PlannedLive)
class PlannedLiveAdmin(admin.ModelAdmin):
    list_display = ("name", "owner", "module", "starts_at", "session")
    list_filter = ("module",)
    list_select_related = ("owner", "session__creation")
    search_fields = ("name",)
    raw_id_fields = ("owner", "session")
