"""Only what's needed to help someone: how much there is, never what's in a journal."""

from django.contrib import admin

from apps.journal.models import Shelf


@admin.register(Shelf)
class ShelfAdmin(admin.ModelAdmin):
    list_display = ("owner", "revision")
    raw_id_fields = ("owner",)
    readonly_fields = ("revision",)
