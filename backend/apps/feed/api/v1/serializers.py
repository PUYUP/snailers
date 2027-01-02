from collections import Counter
from collections.abc import Iterable
from typing import Any, cast

from django.db.models import QuerySet, TextChoices
from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.models import Item, ItemPhoto, Usage
from apps.collection.sharing import in_drawer, is_shared, share_url
from apps.comments import queries as comments
from apps.core.media import shown_url
from apps.feed import challenges, queries
from apps.feed.models import Report, Sticker
from apps.feed.services import NAMELESS
from apps.feed.web import PLURAL, page_url
from apps.journal.models import Made
from apps.modules.clients import hobby_of
from apps.modules.registry import Module
from apps.users.models import Profile, User, WhoComments


def profile_of(user: User) -> Profile | None:
    try:
        return user.profile
    except Profile.DoesNotExist:
        return None


class AuthorSerializer(serializers.Serializer[Any]):
    """Who made it. Never the email."""

    handle = serializers.SerializerMethodField(help_text="@handle without the @, or null.")
    name = serializers.SerializerMethodField()
    avatar = serializers.SerializerMethodField(help_text="Signed URL, or null.")

    def get_handle(self, user: User) -> str | None:
        profile = profile_of(user)
        return profile.handle if profile else None

    def get_name(self, user: User) -> str:
        return user.name or _("A collector")

    def get_avatar(self, user: User) -> str | None:
        profile = profile_of(user)
        return shown_url(profile.avatar, self.context.get("request")) if profile else None


def cover_of(item: Item, request: Any) -> str | None:
    photo = next(iter(item.photos.all()), None)
    return shown_url(photo.thumbnail or photo.image, request) if photo else None


class DrawerItemSerializer(serializers.Serializer[Any]):
    """A material or tool its owner shows. Never what it cost, where it's from or how
    many are left."""

    id = serializers.UUIDField()
    name = serializers.CharField()
    kind = serializers.ChoiceField(Item.Kind.choices)
    sensitive = serializers.BooleanField(help_text="Blur until the viewer chooses to see it.")
    thumbnail = serializers.SerializerMethodField(help_text="Its cover, signed; or null.")

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_thumbnail(self, item: Item) -> str | None:
        return cover_of(item, self.context.get("request"))


class DrawerTagSerializer(serializers.Serializer[Any]):
    name = serializers.CharField()
    count = serializers.IntegerField()


class AuthorProfileSerializer(AuthorSerializer):
    bio = serializers.SerializerMethodField()
    creations = serializers.IntegerField(help_text="Public creations.")
    pages = serializers.IntegerField(help_text="Of digital journals, in the feed.")
    made = serializers.IntegerField(
        help_text="Stickers, stamps and washi of their own on their profile."
    )
    follower_count = serializers.IntegerField()
    following_count = serializers.IntegerField()
    is_following = serializers.BooleanField(help_text="I follow them.")
    live_bell = serializers.BooleanField(
        help_text="I asked to hear when they go live, without following them."
    )
    drawer = serializers.SerializerMethodField(help_text="Materials and tools they show.")
    drawer_tags = serializers.SerializerMethodField(help_text="Hashtags on those, most first.")
    favorites = serializers.SerializerMethodField(help_text="Of those, in the maker's order.")

    web_url = serializers.SerializerMethodField(
        help_text="Their page on the web in this app's hobby; null unless they turned it on."
    )

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_web_url(self, user: User) -> str | None:
        profile = profile_of(user)
        request = self.context.get("request")
        hobby = hobby_of(request)
        if profile is None or hobby not in profile.web_pages:
            return None
        return page_url(profile, hobby, request)

    def _drawer(self, user: User) -> QuerySet[Item]:
        return queries.drawer(self.context["request"].user, user)

    def get_drawer(self, user: User) -> int:
        return self._drawer(user).count()

    @extend_schema_field(DrawerTagSerializer(many=True))
    def get_drawer_tags(self, user: User) -> list[dict[str, Any]]:
        return queries.drawer_tags(self.context["request"].user, user)

    @extend_schema_field(DrawerItemSerializer(many=True))
    def get_favorites(self, user: User) -> list[dict[str, Any]]:
        items = self._drawer(user).filter(favorite__isnull=False).order_by("favorite")
        return list(DrawerItemSerializer(items, many=True, context=self.context).data)

    def get_bio(self, user: User) -> str:
        profile = profile_of(user)
        return profile.bio if profile else ""


class SuggestedAuthorSerializer(AuthorSerializer):
    """A maker worth following, with a taste of what they make."""

    photos = serializers.SerializerMethodField(help_text="Newest creations: signed thumbnails.")
    creations = serializers.IntegerField(help_text="Public ones of the last 30 days.")
    lives = serializers.IntegerField(help_text="Times live in public, in the last 30 days.")

    @extend_schema_field(serializers.ListField(child=serializers.URLField()))
    def get_photos(self, user: User) -> list[str | None]:
        request = self.context.get("request")
        return [shown_url(photo.thumbnail or photo.image, request) for photo in self._taste(user)]

    def _taste(self, user: User) -> list[ItemPhoto]:
        return self.context["taste"].get(user.pk, [])


def photos_of(photos: Iterable[ItemPhoto], request: Any) -> list[dict[str, Any]]:
    return [
        {
            "image": shown_url(photo.image, request),
            "thumbnail": shown_url(photo.thumbnail or photo.image, request),
            "aspect_ratio": photo.aspect_ratio,
            "caption": photo.caption,
        }
        for photo in photos
    ]


class FeedPhotoSerializer(serializers.Serializer[Any]):
    image = serializers.URLField(help_text="Signed.")
    thumbnail = serializers.URLField()
    aspect_ratio = serializers.FloatField(help_text="Width / height.")
    caption = serializers.CharField(help_text="The maker's words, or empty.")


class SeenOnSerializer(serializers.Serializer[Any]):
    """A creation something was used in."""

    id = serializers.UUIDField()
    name = serializers.CharField()
    sensitive = serializers.BooleanField()
    thumbnail = serializers.SerializerMethodField()

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_thumbnail(self, item: Item) -> str | None:
        return cover_of(item, self.context.get("request"))


class DrawerItemDetailSerializer(DrawerItemSerializer):
    description = serializers.CharField()
    tags = serializers.SerializerMethodField()
    author = AuthorSerializer(source="owner")
    photos = serializers.SerializerMethodField(help_text="Cover first.")
    times_used = serializers.IntegerField(help_text="In creations, private ones counted too.")
    seen_on = serializers.SerializerMethodField(help_text="Public creations made with it.")
    wished = serializers.BooleanField(help_text="On my wishlist, or mine since.")
    mine = serializers.SerializerMethodField()
    share_url = serializers.SerializerMethodField()

    def get_tags(self, item: Item) -> list[str]:
        return sorted(tag.name for tag in item.tags.all())

    @extend_schema_field(FeedPhotoSerializer(many=True))
    def get_photos(self, item: Item) -> list[dict[str, Any]]:
        return photos_of(item.photos.all(), self.context.get("request"))

    @extend_schema_field(SeenOnSerializer(many=True))
    def get_seen_on(self, item: Item) -> list[dict[str, Any]]:
        pages = queries.seen_on(self.context["request"].user, item)
        return list(SeenOnSerializer(pages, many=True, context=self.context).data)

    def get_mine(self, item: Item) -> bool:
        return bool(item.owner_id == self.context["request"].user.pk)

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_share_url(self, item: Item) -> str | None:
        return share_url(item, self.context.get("request"))


class FeedMaterialSerializer(serializers.Serializer[Any]):
    """A material or tool the creation was made with (shared ones only)."""

    item_id = serializers.UUIDField(
        allow_null=True, help_text="To open it in the maker's drawer; null if it isn't public."
    )
    usage_id = serializers.UUIDField(help_text="This use of it, as in the item's history.")
    name = serializers.CharField()
    kind = serializers.ChoiceField(Item.Kind.choices)
    part_name = serializers.CharField(allow_null=True, help_text="Design used, if any.")
    quantity = serializers.IntegerField(allow_null=True, help_text="Null for tools.")
    thumbnail = serializers.URLField(allow_null=True)
    share_url = serializers.URLField(allow_null=True, help_text="Its own public page.")


class StickerSerializer(serializers.Serializer[Any]):
    sticker = serializers.ChoiceField(Sticker.Kind.choices)
    count = serializers.IntegerField()
    mine = serializers.BooleanField(help_text="I stuck one on too.")


class _StickersMixin(serializers.Serializer[Any]):
    stickers = serializers.SerializerMethodField(help_text="Those on it, most first.")

    @extend_schema_field(StickerSerializer(many=True))
    def get_stickers(self, item: Item) -> list[dict[str, Any]]:
        counts = Counter(getattr(item, "stuck", []))
        mine = set(getattr(item, "stuck_by_me", []))
        return [
            {"sticker": kind, "count": count, "mine": kind in mine}
            for kind, count in sorted(counts.items(), key=lambda one: (-one[1], one[0]))
        ]


class FeedItemSerializer(_StickersMixin):
    id = serializers.UUIDField()
    kind = serializers.ChoiceField(
        Item.Kind.choices, help_text="A creation, or the page of a digital journal."
    )
    module = serializers.ChoiceField(Module.choices)
    name = serializers.CharField()
    description = serializers.CharField()
    tags = serializers.SerializerMethodField()
    sensitive = serializers.BooleanField(help_text="Blur until the viewer chooses to see it.")
    published_at = serializers.DateTimeField(
        allow_null=True, help_text="Null while still being made (a live session's draft)."
    )
    pack = serializers.CharField(help_text="The washi pack it wears; empty for the everyday one.")
    author = AuthorSerializer(source="owner")
    visibility = serializers.ChoiceField(Item.Visibility.choices, help_text="Who it's for.")
    photos = serializers.SerializerMethodField(
        help_text="Cover first. Lists hold the first few; the creation itself has them all."
    )
    photo_count = serializers.IntegerField(help_text="How many it has in all.")
    materials = serializers.SerializerMethodField(help_text="Materials first, then tools.")
    hidden_materials = serializers.SerializerMethodField(help_text="Private ones, not listed.")
    like_count = serializers.IntegerField()
    collect_count = serializers.IntegerField()
    liked = serializers.BooleanField(help_text="By me.")
    collected = serializers.BooleanField(help_text="By me.")
    comment_count = serializers.IntegerField(help_text="Without the replies to them.")
    who_comments = serializers.SerializerMethodField(help_text="Who may, as the maker chose.")
    can_comment = serializers.SerializerMethodField(help_text="I may.")
    share_url = serializers.SerializerMethodField()
    live_session_id = serializers.SerializerMethodField(
        help_text="The live session it was made in: its moments tell the story. Or null."
    )
    has_sound = serializers.BooleanField(help_text="There's something to hear: `sound/heard/`.")
    mine = serializers.SerializerMethodField()
    challenge = serializers.SerializerMethodField(
        help_text="The title of the weekly challenge it took part in, or null."
    )

    def _request(self) -> Any:
        return self.context.get("request")

    def get_challenge(self, item: Item) -> str | None:
        if not item.tags.all():
            return None
        # Asked for once for a whole list.
        context = cast(dict[str, Any], self.context)
        if "challenges" not in context:
            context["challenges"] = challenges.by_week()
        return challenges.joined_with(item, context["challenges"])

    @extend_schema_field(serializers.ChoiceField(WhoComments.choices))
    def get_who_comments(self, item: Item) -> str:
        return comments.who_comments(item)

    def get_can_comment(self, item: Item) -> bool:
        request = self._request()
        return request is not None and comments.can_comment(request.user, item)

    def _opened(self) -> bool:
        """On its own page, not in a list."""
        return getattr(self.context.get("view"), "action", None) == "retrieve"

    @extend_schema_field(serializers.UUIDField(allow_null=True))
    def get_live_session_id(self, item: Item) -> str | None:
        session = getattr(item, "live_session", None)
        return str(session.pk) if session else None

    def get_mine(self, item: Item) -> bool:
        request = self._request()
        return request is not None and item.owner_id == request.user.pk

    def _names(self, item: Item, material: Item) -> bool:
        """Private materials have no name, except for the maker on the creation's page."""
        return is_shared(material) or (self._opened() and self.get_mine(item))

    def get_tags(self, item: Item) -> list[str]:
        return sorted(tag.name for tag in item.tags.all())

    @extend_schema_field(FeedPhotoSerializer(many=True))
    def get_photos(self, item: Item) -> list[dict[str, Any]]:
        return photos_of(item.photos.all(), self._request())  # as many as `for_cards` gave

    def _usages(self, item: Item) -> list[Usage]:
        return getattr(item, "active_usages", [])

    @extend_schema_field(FeedMaterialSerializer(many=True))
    def get_materials(self, item: Item) -> list[dict[str, Any]]:
        shown = [u for u in self._usages(item) if self._names(item, u.material)]
        shown.sort(key=lambda u: u.material.kind == Item.Kind.DURABLE)  # tools last
        return [
            {
                "usage_id": u.pk,
                "item_id": u.material.pk if in_drawer(u.material) else None,
                "name": u.material.name,
                "kind": u.material.kind,
                "part_name": (u.part.name or None) if u.part else None,
                "quantity": u.quantity,
                "thumbnail": next(
                    (
                        shown_url(p.thumbnail or p.image, self._request())
                        for p in u.material.photos.all()
                    ),
                    None,
                ),
                "share_url": share_url(u.material, self._request()),
            }
            for u in shown
        ]

    def get_hidden_materials(self, item: Item) -> int:
        return sum(1 for u in self._usages(item) if not self._names(item, u.material))

    @extend_schema_field(serializers.URLField(allow_null=True))
    def get_share_url(self, item: Item) -> str | None:
        return share_url(item, self._request())


class ReactionsSerializer(_StickersMixin):
    like_count = serializers.IntegerField()
    collect_count = serializers.IntegerField()
    liked = serializers.BooleanField()
    collected = serializers.BooleanField()


class ReportSerializer(serializers.Serializer[Any]):
    reason = serializers.ChoiceField(Report.Reason.choices)
    note = serializers.CharField(required=False, allow_blank=True, max_length=1000)


class ReportState(TextChoices):
    OPEN = "open"  # nobody looked yet
    REMOVED = "removed"
    KEPT = "kept"


class ReportAbout(TextChoices):
    CREATION = "creation"
    PAGE = "page"
    MADE = "made"
    COMMENT = "comment"
    MATERIAL = "material"
    TOOL = "tool"
    PERSON = "person"


class SentReportSerializer(serializers.ModelSerializer[Report]):
    about = serializers.SerializerMethodField()
    subject = serializers.SerializerMethodField(help_text="What it's called, or whose name.")
    handle = serializers.SerializerMethodField(help_text="Whose it is, or null.")
    state = serializers.SerializerMethodField()

    class Meta:
        model = Report
        fields = ("id", "about", "subject", "handle", "reason", "note", "created_at", "state")
        read_only_fields = fields

    @extend_schema_field(serializers.ChoiceField(ReportAbout.choices))
    def get_about(self, report: Report) -> str:
        if report.made_id:
            return ReportAbout.MADE
        if report.said is not None:
            return ReportAbout.COMMENT
        if report.item is None:
            return ReportAbout.PERSON
        return {
            Item.Kind.CREATION: ReportAbout.CREATION,
            Item.Kind.PAGE: ReportAbout.PAGE,
            Item.Kind.CONSUMABLE: ReportAbout.MATERIAL,
        }.get(Item.Kind(report.item.kind), ReportAbout.TOOL)

    def get_subject(self, report: Report) -> str:
        if report.made:
            return _(PLURAL[Made.Kind(report.made.kind)])
        return _("A collector") if report.subject == NAMELESS else report.subject

    def get_handle(self, report: Report) -> str | None:
        profile = profile_of(report.person)
        return profile.handle if profile else None

    @extend_schema_field(serializers.ChoiceField(ReportState.choices))
    def get_state(self, report: Report) -> str:
        if report.resolved_at is None:
            return ReportState.OPEN
        return ReportState(report.outcome or ReportState.KEPT)


class FeedTagSerializer(serializers.Serializer[Any]):
    """A hashtag in the feed."""

    name = serializers.CharField(help_text="Without the #.")
    people = serializers.IntegerField(help_text="How many use it.")
    posts = serializers.IntegerField()
    followers = serializers.IntegerField(help_text="How many follow it, whoever uses it.")
    following = serializers.SerializerMethodField()

    def get_following(self, tag: dict[str, Any]) -> bool:
        return tag["name"] in self.context["followed"]


class ChallengeSerializer(serializers.Serializer[dict[str, Any]]):
    tag = serializers.CharField(help_text="The hashtag to take part with, without the #.")
    title = serializers.CharField(help_text="In the language of the request.")
    text = serializers.CharField()
    ends_at = serializers.DateTimeField()
    joined = serializers.BooleanField(help_text="I shared something with it this week.")
    people = serializers.IntegerField(help_text="Who shared something with it this week.")
    posts = serializers.IntegerField()
