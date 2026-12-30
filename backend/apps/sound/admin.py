"""Of what's on its way, or kept for its maker, only that it is: never what's to be heard. What
others hear excerpts of can be listened to: someone may have reported it."""

from django.contrib import admin
from django.utils.html import format_html

from apps.core.media import signed_url
from apps.sound.models import Handover, Kept, Share


@admin.register(Handover)
class HandoverAdmin(admin.ModelAdmin):
    list_display = ("id", "owner", "size", "created_at", "taken_at")
    list_select_related = ("owner",)
    raw_id_fields = ("owner",)
    fields = ("owner", "ms", "size", "created_at", "taken_at")
    readonly_fields = fields


@admin.register(Kept)
class KeptAdmin(admin.ModelAdmin):
    list_display = ("id", "owner", "kind", "ms", "size", "created_at")
    list_select_related = ("owner",)
    raw_id_fields = ("owner",)
    fields = ("owner", "kind", "ms", "size", "created_at")
    readonly_fields = fields


@admin.register(Share)
class ShareAdmin(admin.ModelAdmin):
    list_display = ("id", "owner", "creation", "heard", "ms", "changed_at")
    list_select_related = ("owner", "creation")
    raw_id_fields = ("owner", "creation")
    search_fields = ("creation__id",)
    fields = ("owner", "creation", "kind", "heard", "ms", "changed_at", "listen")
    readonly_fields = fields

    @admin.display(description="Listen")
    def listen(self, share: Share) -> str:
        url = signed_url(share.file)
        return format_html('<audio controls src="{}"></audio>', url) if url else "-"
