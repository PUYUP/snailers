from collections.abc import Callable
from typing import Any, cast

from django.contrib import admin, messages
from django.db.models import Case, QuerySet, Value, When
from django.db.models.fields.files import FieldFile
from django.http import HttpRequest
from django.urls import reverse
from django.utils.html import format_html, format_html_join
from django.utils.safestring import SafeString
from rest_framework.exceptions import ValidationError

from apps.core.media import signed_url
from apps.feed import services
from apps.feed.models import Challenge, ChallengeWeek, QuietTag, Report
from apps.journal.models import Made, Picture, Washi
from apps.live.models import LiveUpdate
from apps.users.models import User


class StateFilter(admin.SimpleListFilter):
    """Opens at what still needs a decision."""

    title = "state"
    parameter_name = "state"

    def lookups(self, request: HttpRequest, model_admin: Any) -> list[tuple[str, str]]:
        return [("done", "Decided"), ("all", "All")]

    def choices(self, changelist: Any) -> Any:
        first, *others = super().choices(changelist)
        yield {**first, "display": "To decide"}
        yield from others

    def queryset(self, request: HttpRequest, queryset: QuerySet[Report]) -> QuerySet[Report]:
        match self.value():
            case None:
                return queryset.filter(resolved_at__isnull=True)
            case "done":
                return queryset.filter(resolved_at__isnull=False)
        return queryset


def _pictures(files: list[FieldFile], height: int) -> SafeString:
    return format_html_join(
        " ",
        '<img src="{}" alt="" loading="lazy" style="height:{}px;border-radius:6px">',
        ((signed_url(file), height) for file in files if file),
    )


@admin.register(Report)
class ReportAdmin(admin.ModelAdmin):
    """Moderation queue: agree (take down, suspend) or dismiss. A child's safety first."""

    list_display = ("look", "subject", "about", "reason", "person", "created_at", "outcome")
    list_display_links = ("look", "subject")
    list_filter = (StateFilter, "reason")
    list_select_related = ("item", "made", "comment", "person__profile")
    list_per_page = 50
    search_fields = ("subject", "said", "note", "person__email", "person__profile__handle")
    fields = (
        "about",
        "subject",
        "reason",
        "note",
        "pictures",
        "words",
        "person_link",
        "times_reported",
        "user",
        "created_at",
        "resolved_at",
        "outcome",
    )
    readonly_fields = fields
    actions = ("agree", "suspend_person", "dismiss")

    def has_add_permission(self, request: HttpRequest, obj: Any = None) -> bool:
        return False

    def get_queryset(self, request: HttpRequest) -> QuerySet[Report]:
        urgent = When(reason=Report.Reason.CHILD_SAFETY, then=Value(0))
        return (
            super()
            .get_queryset(request)
            .order_by(Case(urgent, default=Value(1)), "-created_at")
            .prefetch_related("item__photos", "comment__photos")
        )

    @admin.display(description="")
    def look(self, report: Report) -> SafeString | str:
        if report.made:
            return self._made(report, 56)
        if report.said is not None:
            return self._with_it(report, 56)
        if report.item is None:
            profile = getattr(report.person, "profile", None)
            return _pictures([profile.avatar], 56) if profile and profile.avatar else "—"
        photo = next(iter(report.item.photos.all()), None)
        return _pictures([photo.thumbnail or photo.image], 56) if photo else "—"

    def _with_it(self, report: Report, height: int) -> SafeString | str:
        photos = report.comment.photos.all() if report.comment else []
        return _pictures([photo.image for photo in photos], height) or "—"

    def _made(self, report: Report, height: int) -> SafeString | str:
        if report.made is None:
            return "—"
        names = [report.made.key]
        washi = Washi.objects.filter(owner=report.person_id, key=report.made.key).first()
        if washi and report.made.kind == Made.Kind.WASHI:
            names = washi.pictures
        kept = Picture.objects.filter(owner=report.person_id, key__in=names)
        return _pictures([picture.file for picture in kept], height) or "—"

    @admin.display
    def about(self, report: Report) -> str:
        if report.said is not None:
            return "Comment" if report.comment else "Comment (gone since)"
        about = report.item or report.made
        return about.get_kind_display() if about else "Person"

    @admin.display
    def pictures(self, report: Report) -> SafeString | str:
        """Everything others saw: its photos, and those of the live session."""
        if report.made:
            return self._made(report, 260)
        if report.said is not None:
            return self._with_it(report, 260)
        if report.item is None:
            return self.look(report)
        files = [photo.image for photo in report.item.photos.all()]
        updates = LiveUpdate.objects.filter(session__creation=report.item).exclude(image="")
        return _pictures([*files, *(update.image for update in updates)], 260) or "—"

    @admin.display
    def words(self, report: Report) -> str:
        """What they wrote on it, or about themselves."""
        if report.said is not None:
            since = ""
            if report.comment is None or report.comment.deleted_at:
                since = "(taken back since)"
            elif report.comment.text != report.said:
                since = f"Now:\n{report.comment.text}"
            return "\n\n".join(filter(None, [report.said or "—", since]))
        if report.item is None:
            profile = getattr(report.person, "profile", None)
            return (profile.bio if profile else "") or "—"
        notes = LiveUpdate.objects.filter(session__creation=report.item).exclude(note="")
        words = [report.item.name, report.item.description, *(update.note for update in notes)]
        return "\n".join(filter(None, words))

    @admin.display(description="person")
    def person_link(self, report: Report) -> SafeString:
        return format_html(
            '<a href="{}">{}</a>{}',
            reverse("admin:users_user_change", args=[report.person_id]),
            report.person,
            "" if report.person.is_active else " (suspended)",
        )

    @admin.display
    def times_reported(self, report: Report) -> str:
        """How often this person was, and how often moderators agreed."""
        reports = Report.objects.filter(person=report.person_id)
        agreed = reports.filter(outcome=Report.Outcome.REMOVED).count()
        return f"{reports.count()} (removed: {agreed})"

    def _run(self, request: HttpRequest, work: Callable[[], None], done: str) -> None:
        try:
            work()
        except ValidationError as error:
            messages.error(request, " ".join(str(line) for line in cast(list[Any], error.detail)))
        else:
            messages.success(request, done)

    @admin.action(description="Take down what was reported; suspend a person")
    def agree(self, request: HttpRequest, reports: QuerySet[Report]) -> None:
        chosen = list(reports.select_related("item", "made", "comment", "person"))
        self._run(request, lambda: services.act_on(chosen, cast(User, request.user)), "Done.")

    @admin.action(description="Take it down and suspend whose it is")
    def suspend_person(self, request: HttpRequest, reports: QuerySet[Report]) -> None:
        chosen = list(reports.select_related("item", "made", "comment", "person"))
        moderator = cast(User, request.user)
        self._run(
            request,
            lambda: services.act_on(chosen, moderator, suspending=True),
            "Suspended.",
        )

    @admin.action(description="Dismiss (nothing wrong)")
    def dismiss(self, request: HttpRequest, reports: QuerySet[Report]) -> None:
        services.dismiss(list(reports))
        messages.success(request, "Dismissed.")


@admin.register(QuietTag)
class QuietTagAdmin(admin.ModelAdmin):
    """Hashtags that aren't among the busy ones, nor found by searching."""

    list_display = ("name", "created_at")
    search_fields = ("name",)


@admin.register(Challenge)
class ChallengeAdmin(admin.ModelAdmin):
    """The themes of the weekly challenge. The one that wasn't there for the longest time is
    next, by position."""

    list_display = ("tag", "title", "position", "active", "last")
    list_editable = ("position", "active")
    search_fields = ("tag", "words")

    @admin.display
    def title(self, challenge: Challenge) -> str:
        return str(challenge.words.get("en", {}).get("title", ""))

    @admin.display
    def last(self, challenge: Challenge) -> str:
        week = challenge.weeks.first()
        return str(week.monday) if week else "—"


@admin.register(ChallengeWeek)
class ChallengeWeekAdmin(admin.ModelAdmin):
    """What each week had. Add one for a week to come to choose its theme."""

    list_display = ("monday", "challenge")
    list_select_related = ("challenge",)
    autocomplete_fields = ("challenge",)
