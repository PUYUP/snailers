"""A maker's page on the web, for a link in a bio: snailog.com/journal/@handle, one per
hobby, as their profile looks in the app (its author_page.dart and feed_card.dart). Off until
they turn it on; then anyone sees what's public of theirs in that hobby, without an account."""

import datetime as dt
from collections.abc import Iterable
from typing import Any, cast
from urllib.parse import quote

from django.conf import settings
from django.core.paginator import Paginator
from django.db.models import Count, QuerySet
from django.http import Http404, HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404, render
from django.urls import reverse
from django.utils import timezone
from django.utils.translation import gettext as _
from django.utils.translation import gettext_noop

from apps.collection.models import Item
from apps.collection.sharing import share_url, shared_items
from apps.core.media import signed_url
from apps.feed import queries
from apps.feed.looks import LOOKS
from apps.feed.models import Follow
from apps.journal import drawn, made
from apps.journal.models import Made
from apps.modules import web
from apps.modules.registry import BY_PATH, BY_SLUG, Module
from apps.users.models import Profile, User

FEW = 2  # of what something was made with, in a list
SHORT, LONG = 60, 78  # of washi, in millimetres: among other things, and by itself
PLURAL = {
    Made.Kind.WASHI: gettext_noop("Washi"),
    Made.Kind.POSTAGE: gettext_noop("Postage stamps"),
    Made.Kind.STICKER: gettext_noop("Stickers"),
    Made.Kind.STAMP: gettext_noop("Stamps"),
}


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


def _when(at: dt.datetime | None) -> str:
    """As in the app: "5m", "3h", "2d", then the date."""
    if at is None:
        return ""
    age = timezone.now() - at
    minutes = int(age.total_seconds() // 60)
    if minutes < 60:
        return _("%(minutes)sm") % {"minutes": minutes} if minutes > 0 else _("now")
    if minutes < 24 * 60:
        return _("%(hours)sh") % {"hours": minutes // 60}
    return _("%(days)sd") % {"days": age.days} if age.days < 7 else web.day(at)


def _cards(items: Iterable[Item], request: HttpRequest) -> list[dict[str, Any]]:
    """What the feed in the app shows of each."""
    from apps.feed.api.v1.serializers import FeedItemSerializer  # it needs `page_url`

    items = list(items)
    cards = []
    given = FeedItemSerializer(items, many=True, context={"request": request}).data
    for item, card in zip(items, given, strict=True):
        blurred = {u.pk for u in getattr(item, "active_usages", []) if u.material.sensitive}
        used: dict[Any, dict[str, Any]] = {}
        for one in card["materials"]:
            row = used.setdefault(
                one["item_id"] or one["share_url"],
                {
                    "name": one["name"],
                    "url": one["share_url"],
                    "photo": None if one["usage_id"] in blurred else one["thumbnail"],
                    "tool": one["kind"] == Item.Kind.DURABLE,
                    "count": 0,
                },
            )
            row["count"] += one["quantity"] or 0
        ratio = card["photos"][0]["aspect_ratio"] if card["photos"] else 1
        page = item.kind == Item.Kind.PAGE
        cards.append(
            {
                "name": item.name,
                "words": item.description,
                "url": card["share_url"],
                "photos": card["photos"],
                "photo_count": card["photo_count"],
                "ratio": max(ratio, 0.6) if page else min(max(ratio, 3 / 4), 4 / 3),
                "page": page,
                "live": bool(card["live_session_id"]),
                "when": _when(item.published_at),
                "tags": card["tags"],
                "challenge": card["challenge"],
                "likes": card["like_count"],
                "collects": card["collect_count"],
                "stickers": [one["sticker"] for one in card["stickers"][:3]],
                "stuck": sum(one["count"] for one in card["stickers"]),
                "used": list(used.values())[:FEW],
                "more": max(0, len(used) - FEW),
                "hidden": card["hidden_materials"],
                # Never seen in a list as something it isn't: an unknown pack is the everyday one.
                "pack": item.pack if item.pack in LOOKS["papers"] else "",
                "paper": LOOKS["papers"].get(item.pack),
            }
        )
    return cards


def _gear(items: Iterable[Item], request: HttpRequest) -> list[dict[str, Any]]:
    cards = []
    for item in items:
        photo = next(iter(item.photos.all()), None)
        cards.append(
            {
                "name": item.name,
                "url": share_url(item, request),
                "photo": signed_url(photo.thumbnail or photo.image, request) if photo else None,
            }
        )
    return cards


def _handmade(things: Iterable[Made], looks_at: str, request: HttpRequest) -> list[dict[str, Any]]:
    cards = []
    for one in made.looks(things, request):
        kind, urls = one["made"].kind, {p["name"]: p["url"] for p in one["pictures"]}
        washi = kind == Made.Kind.WASHI
        cards.append(
            {
                "kind": kind,
                "label": _(PLURAL[Made.Kind(kind)]),
                "usable": one["made"].usable,
                "photo": None if washi else urls.get(one["made"].key),
                "short": drawn.washi(one["look"], urls, looks_at, SHORT) if washi else "",
                "long": drawn.washi(one["look"], urls, looks_at, LONG) if washi else "",
            }
        )
    return cards


def _chips(counts: Iterable[tuple[str, str, int]], chosen: str, name: str) -> list[dict[str, Any]]:
    return [
        {"label": label, "count": count, "on": key == chosen, "query": f"{name}={quote(key)}"}
        for key, label, count in counts
    ]


def _show(profile: Profile, module: str, request: HttpRequest, looks_at: str) -> dict[str, Any]:
    """The tabs of the profile in the app, and what's on the one that's open."""
    asked = request.GET
    public = _public(profile, module)
    drawer = public.exclude(kind__in=Item.MADE).filter(status=Item.Status.ACTIVE)
    handmade = (
        Made.objects.filter(made.on_profiles(), owner=profile.user)
        if module == Module.JOURNALING
        else Made.objects.none()
    )
    kinds = {
        one["kind"]: one["n"] for one in handmade.values("kind").order_by().annotate(n=Count("pk"))
    }
    tabs = [
        ("paper", _("Paper journal"), public.filter(kind=Item.Kind.CREATION).count()),
        ("digital", _("Digital journal"), public.filter(kind=Item.Kind.PAGE).count()),
        ("handmade", _("Handmade"), sum(kinds.values())),
        ("drawer", _("Drawer"), drawer.count()),
    ]
    tabs = [one for one in tabs if one[2]]
    here = [key for key, *_ in tabs]
    tab = asked.get("show", "")
    if tab not in here:
        tab = here[0] if here else ""
    shown: dict[str, Any] = {"tab": tab, "tabs": _chips(tabs, tab, "show"), "chips": []}
    ways, things, each = f"show={tab}", cast("QuerySet[Any]", public.none()), 12
    if tab in ("paper", "digital"):
        kind = Item.Kind.PAGE if tab == "digital" else Item.Kind.CREATION
        things = queries.for_cards(public.filter(kind=kind), profile.user)
        things = things.order_by("-published_at", "-pk")
    elif tab == "handmade":
        kind_of = asked.get("kind", "")
        kind_of = kind_of if kind_of in kinds else ""
        named = [(k.value, _(PLURAL[k]), kinds[k]) for k in PLURAL if k in kinds]
        shown["chips"] = _chips([("", _("All"), sum(kinds.values())), *named], kind_of, "kind")
        shown["kind"] = kind_of
        things = (handmade.filter(kind=kind_of) if kind_of else handmade).order_by(
            "-shown_at", "-pk"
        )
        ways, each = f"{ways}&kind={kind_of}", 30
    elif tab == "drawer":
        tags = queries.drawer_tags(profile.user, profile.user)
        tag = asked.get("tag", "")
        tag = tag if tag in {one["name"] for one in tags} else ""
        if tags:
            named = [(one["name"], f"#{one['name']}", one["count"]) for one in tags]
            shown["chips"] = _chips([("", _("All"), drawer.count()), *named], tag, "tag")
        favorites = drawer.filter(favorite__isnull=False).order_by("favorite")
        shown["favorites"] = _gear(favorites.prefetch_related("photos")[:4], request)
        things = (drawer.filter(tags__name=tag) if tag else drawer).prefetch_related("photos")
        things = things.order_by("-shown_at", "-pk")
        ways, each = f"{ways}&tag={quote(tag)}", 30
    page = Paginator(things, each).get_page(asked.get("page"))
    found = list(page.object_list)
    if tab in ("paper", "digital"):
        shown["cards"] = _cards(found, request)
    elif tab == "handmade":
        shown["made"] = _handmade(found, looks_at, request)
    else:
        shown["gear"] = _gear(found, request)
    return shown | {
        "page": page.number,
        "pages": page.paginator.num_pages,
        "newer": f"{ways}&page={page.number - 1}" if page.has_previous() else "",
        "older": f"{ways}&page={page.number + 1}" if page.has_next() else "",
    }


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
    address = page_url(profile, module.slug, request) or ""
    around = web.links(module.slug, address)
    show = _show(profile, module.slug, request, f"{around['site']}/looks")
    cover = next(
        (one["photos"][0]["thumbnail"] for one in show.get("cards", []) if one["photos"]),
        next((one["photo"] for one in show.get("gear", []) if one["photo"]), None),
    )
    maker = {
        "handle": profile.handle,
        "name": profile.user.name or f"@{profile.handle}",
        "bio": profile.bio,
        "avatar": signed_url(profile.avatar, request),
        "url": address,
        "followers": Follow.objects.filter(followed=profile.user).count(),
        "cover": cover,
    }
    response = render(
        request,
        "feed/maker.html",
        {
            "maker": maker,
            "show": show,
            "tears": [(f"t{long:.0f}", drawn.tear(long)) for long in (SHORT, LONG)],
            **around,
        },
    )
    response["Cache-Control"] = "private, max-age=300"  # photo URLs inside expire
    response["X-Robots-Tag"] = "noindex"  # for who gets the link, not for search engines
    return response
