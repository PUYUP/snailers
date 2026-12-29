"""Only what's needed to help someone: that something is on its way, never what's to be heard."""

from django.contrib import admin

from apps.sound.models import Handover


@admin.register(Handover)
class HandoverAdmin(admin.ModelAdmin):
    list_display = ("id", "owner", "size", "created_at", "taken_at")
    list_select_related = ("owner",)
    raw_id_fields = ("owner",)
    fields = ("owner", "ms", "size", "created_at", "taken_at")
    readonly_fields = fields
