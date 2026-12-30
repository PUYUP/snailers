from django.contrib import admin

from apps.pro.models import Membership


@admin.register(Membership)
class MembershipAdmin(admin.ModelAdmin):
    list_display = ("user", "until", "sound_until", "plan", "renews", "trial", "store")
    list_filter = ("store", "plan", "renews")
    search_fields = ("user__email",)
    raw_id_fields = ("user",)
