from typing import Any

from django.contrib import admin
from django.http import HttpRequest

from apps.collection.models import Item, ItemEvent, ItemPart, Lot, StockMovement, Usage


class ReadOnlyAdminMixin:
    """Writes must go through apps.collection.services so they land in the ledger."""

    def has_add_permission(self, request: HttpRequest, obj: Any = None) -> bool:
        return False

    def has_change_permission(self, request: HttpRequest, obj: Any = None) -> bool:
        return False

    def has_delete_permission(self, request: HttpRequest, obj: Any = None) -> bool:
        return False


class PartInline(ReadOnlyAdminMixin, admin.TabularInline):
    model = ItemPart
    extra = 0
    fields = ("name", "per_unit", "quantity", "is_default")


class LotInline(ReadOnlyAdminMixin, admin.TabularInline):
    model = Lot
    extra = 0
    fields = ("units", "acquired_on", "unit_price", "currency", "place")


class EventInline(ReadOnlyAdminMixin, admin.TabularInline):
    model = ItemEvent
    fk_name = "item"
    extra = 0
    fields = ("type", "payload", "occurred_at", "recorded_at")
    readonly_fields = ("recorded_at",)  # set by itself, so it has no field in a form
    ordering = ("-recorded_at",)


@admin.register(Item)
class ItemAdmin(ReadOnlyAdminMixin, admin.ModelAdmin):
    list_display = ("name", "module", "kind", "status", "visibility", "owner", "created_at")
    list_filter = ("module", "kind", "status", "visibility")
    search_fields = ("name", "owner__email")
    inlines = (PartInline, LotInline, EventInline)


@admin.register(Usage)
class UsageAdmin(ReadOnlyAdminMixin, admin.ModelAdmin):
    list_display = ("material", "creation", "quantity", "occurred_at")


@admin.register(StockMovement)
class StockMovementAdmin(ReadOnlyAdminMixin, admin.ModelAdmin):
    list_display = ("part", "lot", "delta", "reason", "occurred_at")
    list_select_related = ("part__item", "lot__item")
