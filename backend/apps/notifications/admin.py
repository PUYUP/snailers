from django.contrib import admin

from apps.notifications.models import Device, Notification


@admin.register(Notification)
class NotificationAdmin(admin.ModelAdmin):
    list_display = ("type", "module", "recipient", "actor", "read_at", "created_at")
    list_filter = ("type", "module")
    list_select_related = ("recipient", "actor")
    raw_id_fields = ("recipient", "actor", "item", "live_session")


@admin.register(Device)
class DeviceAdmin(admin.ModelAdmin):
    list_display = ("user", "platform", "utc_offset", "last_seen_at")
    list_filter = ("platform",)
    raw_id_fields = ("user",)
