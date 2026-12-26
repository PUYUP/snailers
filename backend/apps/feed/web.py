"""A maker's page on the web, for a link in a bio: snailog.com/journal/@handle, one per
hobby. Off until they turn it on; then anyone sees what's public of theirs in that hobby,
without an account."""

from typing import Any

from django.conf import settings
from django.db.models import QuerySet
from django.http import Http404, HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404, render
from django.urls import reverse

from apps.collection.models import Item
from apps.collection.sharing import share_url, shared_items
from apps.core.media import signed_url
from apps.modules import web
from apps.modules.registry import BY_PATH, BY_SLUG
from apps.users.models import Profile, User

MOST = 12  # of each; the rest is in the app


def page_url(profile: Profile, module: str, request: HttpRequest | None = None) -> str | None:
    """Where it is, or will be once it's on; null without a handle."""
    hobby = BY_SLUG[module]
    if not profile.handle:
        return None
    if settings.SITE_URL:
        return f"{settings.SITE_URL.rstrip('/')}/{hobby.path}/@{profile.handle}"
    path = reverse("maker_page", args=[hobby.path, profile.handle])
    return request.build_absolute_uri(path) if request else path


def public_page_url(owner: User, module: str, request: HttpRequest) -> str | None:
    """Someone's page, if they turned it on."""
    profile = Profile.objects.filter(user=owner, web_pages__contains=[module]).first()
    return page_url(profile, module, request) if profile else None


def _public(profile: Profile, module: str) -> QuerySet[Item]:
    return shared_items().filter(
        owner=profile.user, module=module, visibility=Item.Visibility.PUBLIC, sensitive=False
    )


def _cards(items: QuerySet[Item], request: HttpRequest) -> list[dict[str, Any]]:
    cards = []
    for item in items.prefetch_related("photos")[:MOST]:
        photo = next(iter(item.photos.all()), None)
        cards.append(
            {
                "name": item.name,
                "url": share_url(item, request),
                "photo": signed_url(photo.thumbnail or photo.image, request) if photo else None,
            }
        )
    return cards


def maker_page(request: HttpRequest, hobby: str, handle: str) -> HttpResponse:
    module = BY_PATH.get(hobby)
    if module is None:
        raise Http404
    profile = get_object_or_404(
        Profile.objects.select_related("user"),
        handle=handle.lower(),
        web_pages__contains=[module.slug],
        user__is_active=True,
    )
    public = _public(profile, module.slug)
    creations = public.filter(kind=Item.Kind.CREATION).order_by("-published_at")
    gear = (
        public.exclude(kind=Item.Kind.CREATION)
        .filter(status=Item.Status.ACTIVE)
        .order_by("favorite", "-shown_at")  # the favorites first: nulls come last
    )
    address = page_url(profile, module.slug, request) or ""
    maker = {
        "handle": profile.handle,
        "name": profile.user.name or f"@{profile.handle}",
        "bio": profile.bio,
        "avatar": signed_url(profile.avatar, request),
        "url": address,
        "creations": _cards(creations, request),
        "drawer": _cards(gear, request),
    }
    response = render(
        request, "feed/maker.html", {"maker": maker, **web.links(module.slug, address)}
    )
    response["Cache-Control"] = "private, max-age=300"  # photo URLs inside expire
    response["X-Robots-Tag"] = "noindex"  # for who gets the link, not for search engines
    return response
