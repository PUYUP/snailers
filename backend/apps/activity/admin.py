from django.contrib import admin

from apps.activity.models import Activity


@admin.register(Activity)
class ActivityAdmin(admin.ModelAdmin):
    list_display = ("type", "module", "actor", "item", "occurred_at")
    list_filter = ("module", "type")
    list_select_related = ("actor", "item")
    raw_id_fields = ("actor", "item", "live_session")
