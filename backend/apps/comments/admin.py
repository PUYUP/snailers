from django.contrib import admin, messages
from django.db.models import QuerySet
from django.http import HttpRequest
from django.utils.html import format_html_join
from django.utils.safestring import SafeString

from apps.comments import services
from apps.comments.models import Comment
from apps.core.media import signed_url


@admin.register(Comment)
class CommentAdmin(admin.ModelAdmin):
    """What people said. To read, and to take down; reports have a queue of their own."""

    list_display = ("text", "author", "item", "created_at", "taken_down_at")
    list_filter = (("taken_down_at", admin.EmptyFieldListFilter), "created_at")
    list_select_related = ("author", "item")
    list_per_page = 50
    show_full_result_count = False
    search_fields = ("text", "author__email", "author__profile__handle")
    fields = (
        "text",
        "pictures",
        "author",
        "item",
        "parent",
        "created_at",
        "edited_at",
        "deleted_at",
        "hidden_at",
        "taken_down_at",
    )
    readonly_fields = fields
    actions = ("take_down", "put_back")

    def has_add_permission(self, request: HttpRequest, obj: Comment | None = None) -> bool:
        return False

    def has_delete_permission(self, request: HttpRequest, obj: Comment | None = None) -> bool:
        return False  # with all the replies to it

    @admin.display
    def pictures(self, comment: Comment) -> SafeString | str:
        files = [photo.image for photo in comment.photos.all()]
        return (
            format_html_join(
                " ",
                '<img src="{}" alt="" loading="lazy" style="height:260px;border-radius:6px">',
                ((signed_url(file),) for file in files),
            )
            or "—"
        )

    @admin.action(description="Take down (whoever wrote it hears it)")
    def take_down(self, request: HttpRequest, comments: QuerySet[Comment]) -> None:
        for comment in comments.select_related("author", "item"):
            services.take_down(comment)
        messages.success(request, "Taken down.")

    @admin.action(description="Put back")
    def put_back(self, request: HttpRequest, comments: QuerySet[Comment]) -> None:
        for comment in comments.filter(taken_down_at__isnull=False).select_related("item"):
            services.put_back(comment)
        messages.success(request, "Back again.")
