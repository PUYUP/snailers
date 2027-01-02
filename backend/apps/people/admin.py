from django.contrib import admin

from apps.people.models import Guest


@admin.register(Guest)
class GuestAdmin(admin.ModelAdmin):
    """Who may see what. To look into a complaint; whose thing it is decides, not we."""

    list_display = ("item", "person", "state", "created_at")
    list_filter = ("state", "created_at")
    list_select_related = ("item", "person")
    show_full_result_count = False
    search_fields = ("person__email", "person__profile__handle")

    def has_add_permission(self, request: object) -> bool:
        return False

    def has_change_permission(self, request: object, obj: object = None) -> bool:
        return False
