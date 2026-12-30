"""Only that it's there: never what's to be seen, which is for its maker alone."""

from django.contrib import admin

from apps.video.models import KeptVideo


@admin.register(KeptVideo)
class KeptVideoAdmin(admin.ModelAdmin):
    list_display = ("id", "owner", "ms", "size", "created_at")
    list_select_related = ("owner",)
    raw_id_fields = ("owner",)
    fields = ("owner", "ms", "size", "created_at")
    readonly_fields = fields
