"""However much there is, an answer takes as many queries as when there's a little, and a list
gives a page of it. Every GET of the API is in here: one that's added has to join."""

import datetime as dt
import re
import uuid
from pathlib import Path
from typing import Any

import pytest
from django.contrib.contenttypes.models import ContentType
from django.core.cache import cache
from django.db import connection
from django.test import Client
from django.test.utils import CaptureQueriesContext
from django.utils import timezone
from rest_framework.test import APIClient
from taggit.models import Tag

from apps.activity.models import Activity
from apps.collection.models import Item, ItemEvent, ItemPart, ItemPhoto, Lot, Usage
from apps.comments.models import Comment, CommentLike, CommentPhoto
from apps.core.models import UUIDTaggedItem
from apps.export.tables import TABLES
from apps.feed.models import Block, Challenge, Collect, Follow, Like, Report, TagFollow
from apps.feed.models import Sticker as Stuck
from apps.journal.models import Made, Page, Picture, Post, Recording, Shelf, Sticker, Taking, Thing
from apps.live.models import LiveSession, LiveUpdate, PlannedLive
from apps.notifications.models import Notification
from apps.people.models import Circle, CircleMember, Guest
from apps.sound.models import Handover, Kept, Share
from apps.users.models import Profile, User
from apps.video.models import KeptVideo

pytestmark = pytest.mark.django_db

SPEC = Path(__file__).resolve().parents[2] / "openapi" / "api.v1.yaml"
K, PAGE = Item.Kind, "journal-page"


def _user(name: str) -> User:
    user = User.objects.create(email=f"{name}@example.com", name=name)
    Profile.objects.create(user=user, handle=name, web_pages=["journaling"])
    return user


class Hoard:
    """Two people with a lot, who follow each other and look at each other's things."""

    def __init__(self) -> None:
        self.me, self.ana = _user("me"), _user("ana")
        self.now = timezone.now()
        self.made = 0
        self.one: dict[str, Item] = {}
        for who, owner in (("mine", self.me), ("hers", self.ana)):
            self.one[who] = self._items(owner, K.CREATION, 1)[0]
            self.one[f"{who} washi"] = self._items(owner, K.CONSUMABLE, 1)[0]
        shown = self.one["hers page"] = self._items(self.ana, K.PAGE, 1)[0]
        self.session = LiveSession.objects.create(
            owner=self.ana, creation=self.one["hers"], ended_at=self.now, finished=True, minutes=5
        )
        Challenge.objects.create(tag="theme", words={"en": {"title": "A theme", "text": "Go"}})
        for owner in (self.me, self.ana):
            Shelf.objects.create(owner=owner)
            Page.objects.create(owner=owner, key=PAGE, revision=1)
        self.said = {
            which: Comment.objects.create(item=item, author=self.ana, text="Lovely")
            for which, item in self.one.items()
            if item.kind in Item.MADE
        }
        self.circle = Circle.objects.create(owner=self.me, name="Everyone")
        self.post = Post.objects.create(
            owner=self.ana, key=PAGE, public=True, photo="p", creation=shown, making=True
        )

    def _items(self, owner: User, kind: str, n: int) -> list[Item]:
        self.made += n
        rows = Item.objects.bulk_create(
            Item(
                owner=owner,
                kind=kind,
                name=f"{kind} {self.made - i}",
                visibility="public",
                published_at=self.now if kind in Item.MADE else None,
                shown_at=None if kind in Item.MADE else self.now,
                minutes_spent=5,
                shared_acquisition_fields=["price"],
            )
            for i in range(n)
        )
        ItemPhoto.objects.bulk_create(
            ItemPhoto(item=item, image=f"collection/{item.pk}.jpg", position=0) for item in rows
        )
        ItemPart.objects.bulk_create(
            ItemPart(item=item, is_default=True, quantity=3) for item in rows
        )
        return rows

    def _tag(self, items: list[Item], n: int) -> None:
        kind = ContentType.objects.get_for_model(Item)
        tags = [Tag.objects.create(name=f"tag{self.made}-{i}") for i in range(n)]
        UUIDTaggedItem.objects.bulk_create(
            UUIDTaggedItem(tag=tag, object_id=item.pk, content_type=kind)
            for item in items
            for tag in tags[:2]
        )
        TagFollow.objects.bulk_create(TagFollow(user=self.me, name=tag.name) for tag in tags)

    def more(self, n: int) -> None:
        """`n` more of everything there can be more of."""
        me, ana, now = self.me, self.ana, self.now
        others = [_user(f"u{self.made}x{i}") for i in range(n)]
        Handover.objects.bulk_create(
            Handover(
                owner=me, pk=uuid.uuid4(), room=me.pk, began=i, ms=9, total=n, levels=b"l", size=9
            )
            for i in range(n)
        )
        known = [_user(f"k{self.made}x{i}") for i in range(n)]
        Follow.objects.bulk_create(Follow(follower=me, followed=person) for person in known)
        Guest.objects.bulk_create(
            Guest(item=self.one["mine"], person=person, state=state)
            for people, state in ((known, "in"), (others, "asked"))
            for person in people
        )
        circles = Circle.objects.bulk_create(
            Circle(owner=me, name=f"Group {self.made}-{i}") for i in range(min(n, 9))
        )
        CircleMember.objects.bulk_create(
            CircleMember(circle=circle, person=person)
            for circle in (*circles, self.circle)
            for person in known[:30]
        )
        for who, owner, other in (("mine", me, ana), ("hers", ana, me)):
            creations = self._items(owner, K.CREATION, n)
            pages = self._items(owner, K.PAGE, n)
            washi = self._items(owner, K.CONSUMABLE, n)
            pens = self._items(owner, K.DURABLE, n)
            self._tag([*creations, *pages, *washi, *pens, self.one[f"{who} washi"]], n)
            Item.objects.filter(pk=washi[0].pk).update(status=Item.Status.WANTED)
            Item.objects.filter(pk=pens[0].pk).update(status=Item.Status.BROKEN)
            Lot.objects.bulk_create(
                Lot(item=item, units=2, unit_price=5, currency="IDR", place=f"Shop {i}")
                for item in (*washi, self.one[f"{who} washi"])
                for i in range(2)
            )
            # One of them with a lot of everything, and one used everywhere.
            one, everywhere = self.one[who], self.one[f"{who} washi"]
            ItemPhoto.objects.bulk_create(
                ItemPhoto(item=one, image=f"collection/{uuid.uuid4()}.jpg", position=i)
                for i in range(n)
            )
            Usage.objects.bulk_create(
                Usage(creation=made, material=used, quantity=1, actor=owner)
                for made, used in (
                    *((made, everywhere) for made in creations),
                    *((made, pens[-1]) for made in creations),
                    *((one, each) for each in (*washi, *pens)),
                )
            )
            ItemEvent.objects.bulk_create(
                ItemEvent(
                    item=everywhere,
                    actor=owner,
                    type="used",
                    payload={"creation": {"id": str(made.pk), "name": made.name}},
                )
                for made in creations
            )
            Like.objects.bulk_create(Like(user=other, item=i) for i in (*creations, *pages))
            Collect.objects.bulk_create(Collect(user=other, item=i) for i in (*creations, *pages))
            Stuck.objects.bulk_create(Stuck(user=other, item=i, kind="so_cozy") for i in creations)
            LiveSession.objects.bulk_create(
                LiveSession(owner=owner, creation=i, ended_at=now, finished=True, minutes=5)
                for i in creations
            )
            sessions = LiveSession.objects.filter(creation__in=creations)
            LiveUpdate.objects.bulk_create(
                LiveUpdate(session=live, image=f"live/{uuid.uuid4()}.jpg")
                for live in (*sessions, *([self.session] if owner == ana else []))
                for _ in range(4)
            )
            Share.objects.bulk_create(
                [
                    Share(
                        owner=owner,
                        kind="live",
                        about=str(made.pk),
                        creation=made,
                        heard="excerpts",
                        file="sound/shared/x.m4a",
                        ms=9,
                        parts=[{"at": 0, "began": 1, "ms": 9}],
                    )
                    for made in (*creations, one)
                ],
                ignore_conflicts=True,
            )
            Kept.objects.bulk_create(
                Kept(
                    id=uuid.uuid4(),
                    owner=owner,
                    kind="live",
                    about="one" if i % 4 else f"other{i}",
                    began=i,
                    ms=60_000,
                    levels=b"1" * 120,
                    file="sound/kept/x.m4a",
                    size=9,
                )
                for i in range(n)
            )
            KeptVideo.objects.bulk_create(
                KeptVideo(
                    id=uuid.uuid4(),
                    owner=owner,
                    session=uuid.UUID(int=1),
                    take=uuid.UUID(int=1 if i % 4 else i),
                    began=i,
                    ms=300_000,
                    heard=True,
                    file="video/kept/x.mp4",
                    size=9,
                )
                for i in range(n)
            )
            Activity.objects.bulk_create(
                Activity(actor=owner, module="journaling", type="published", item=item)
                for item in creations
            )
            Activity.objects.create(
                actor=owner,
                module="journaling",
                type="showed",
                item=washi[0],
                payload={"items": [str(item.pk) for item in (*washi, *pens)]},
            )
            Notification.objects.bulk_create(
                Notification(
                    recipient=owner, actor=other, module="journaling", type="liked", item=item
                )
                for item in creations
            )
            self._journal(owner, other, n)
        self._comments(others, n)
        for i, other in enumerate(others):
            made = self._items(other, K.CREATION, 1)[0]
            LiveSession.objects.create(owner=other, creation=made)
            PlannedLive.objects.create(
                owner=other, module="journaling", name="Soon", starts_at=now + dt.timedelta(hours=i)
            )
            Follow.objects.create(follower=other, followed=ana)
            Follow.objects.create(follower=ana, followed=other)
            Report.objects.create(user=me, person=other, item=made, reason="spam", subject="x")
        for i in range(n):
            Block.objects.create(blocker=me, blocked=_user(f"b{self.made}x{i}"))
        # PostgreSQL counts by itself what there is, but not before it's committed: thinking
        # that these tables are empty, it can take minutes for a page of one.
        with connection.cursor() as cursor:
            cursor.execute("ANALYZE")

    def _comments(self, people: list[User], n: int) -> None:
        """Under each creation, and as many replies to each of those."""
        for which, first in self.said.items():
            item = self.one[which]
            said = Comment.objects.bulk_create(
                Comment(item=item, author=person, text=f"So good, @ana! {i}")
                for i, person in enumerate(people)
            )
            Comment.objects.bulk_create(
                Comment(
                    item=item, author=people[i % len(people)], parent=to, path=[to.pk], text="?"
                )
                for to in (first, *said[:8])
                for i in range(n)
            )
            CommentLike.objects.bulk_create(
                CommentLike(user=person, comment=one)
                for person in people
                for one in (first, *said[:8])
            )
            CommentPhoto.objects.bulk_create(
                CommentPhoto(comment=one, image="comments/a.jpg", thumbnail="comments/b.jpg")
                for one in said
            )
            Notification.objects.bulk_create(
                Notification(
                    recipient=item.owner,
                    actor=one.author,
                    module="journaling",
                    type="commented",
                    item=item,
                    comment=one,
                )
                for one in said
            )

    def _journal(self, owner: User, other: User, n: int) -> None:
        keys = [f"k{uuid.uuid4().hex}" for _ in range(n)]
        Picture.objects.bulk_create(
            Picture(
                owner=owner,
                key=key,
                revision=1,
                file=f"journal/{key}.png",
                content_type="image/png",
                size=9,
                width=9,
                height=9,
            )
            for key in keys
        )
        Sticker.objects.bulk_create(
            Sticker(owner=owner, key=key, ratio=1, revision=1) for key in keys
        )
        things = Made.objects.bulk_create(
            Made(owner=owner, kind="sticker", key=key, usable=True, shown_at=self.now)
            for key in keys
        )
        Taking.objects.bulk_create(
            Taking(made=thing, user=other, key=f"{thing.key}_took") for thing in things
        )
        pages = Page.objects.bulk_create(Page(owner=owner, key=key, revision=1) for key in keys)
        pages.append(Page.objects.get(owner=owner, key=PAGE))
        Thing.objects.bulk_create(
            Thing(page=page, key=f"{key}t", position=i, kind="sticker", picture=key)
            for page in pages
            for i, key in enumerate(keys)
        )
        Recording.objects.bulk_create(
            Recording(owner=owner, page=PAGE, key=key, began=i, data=b"x", size=1, seconds=60)
            for i, key in enumerate(keys)
        )


def _ways(hoard: Hoard) -> dict[str, list[str]]:
    """Every path of the API that can be got, and what to ask it."""
    one = hoard.one
    items = "/api/v1/collection/items"
    lists = [
        "kind=creation",
        "inventory=true",
        "inventory=true&low=true",
        "q=wash",
        "retired=true",
        "usable=true",
    ]
    begun = int(hoard.now.timestamp() * 1_000_000)
    photos = ItemPhoto.objects.filter(item__owner=hoard.me).order_by("pk")
    days = "start=2026-01-01&end=2026-12-31"
    year = f"start={hoard.now.date() - dt.timedelta(days=300)}&end={hoard.now.date()}"
    return {
        "/activity/": ["", "?author=ana", "?show=made"],
        "/collection/copy/": [
            "",
            *(f"?after={kind}.{uuid.UUID(int=0).hex}.{begun}" for kind in ("items", "usages")),
            f"?after=events.0.{uuid.UUID(int=0).hex}.{begun}",
            f"?after=since.0.{uuid.UUID(int=0).hex}",
        ],
        "/collection/items/": [f"?{way}" for way in (*lists, "wishlist=true")],
        "/collection/items/{id}/": [
            f"{items}/{one[which].pk}/" for which in ("mine", "mine washi")
        ],
        "/collection/items/{id}/history/": [f"{items}/{one['mine washi'].pk}/history/"],
        "/collection/items/{id}/lots/": [f"{items}/{one['mine washi'].pk}/lots/"],
        "/collection/items/{id}/materials/": [f"{items}/{one['mine'].pk}/materials/"],
        "/collection/items/{id}/use/": [f"{items}/{one['mine washi'].pk}/use/"],
        "/collection/items/{id}/used-in/": [f"{items}/{one['mine washi'].pk}/used-in/"],
        "/collection/items/count/": [f"?{way}" for way in lists],
        "/collection/photos/": [
            f"?ids={','.join(str(pk) for pk in photos.values_list('pk', flat=True)[:50])}"
        ],
        "/collection/tags/": [""],
        "/collection/usages/{id}/": [
            f"/api/v1/collection/usages/{Usage.objects.filter(creation=one['mine'])[0].pk}/"
        ],
        "/export/": ["", *(f"?after={table}." for table in TABLES)],
        "/feed/": ["", "?following=true", "?module=journaling", "?author=ana", "?show=live"],
        "/feed/{id}/": [f"/api/v1/feed/{one[which].pk}/" for which in ("hers", "hers page")],
        "/feed/{item}/comments/": [
            f"/api/v1/feed/{one[which].pk}/comments/{way}"
            for which in ("mine", "hers", "hers page")
            for way in (
                "",
                "?sort=recent&page_size=100",
                f"?parent={hoard.said[which].pk}",
                *(["?hidden=true"] if which == "mine" else []),
            )
        ],
        "/feed/{item}/comments/people/": [
            f"/api/v1/feed/{one['hers'].pk}/comments/people/{way}" for way in ("", "?q=u1")
        ],
        "/feed/comments/{id}/": [
            f"/api/v1/feed/comments/{Comment.objects.filter(parent=hoard.said['hers'])[0].pk}/"
        ],
        "/feed/authors/{handle}/": ["/api/v1/feed/authors/ana/"],
        "/feed/authors/blocked/": ["", "?q=b1"],
        "/feed/authors/suggested/": [""],
        "/feed/challenge/": [""],
        "/feed/collected/": [""],
        "/feed/drawer/": ["?author=ana", "?author=me"],
        "/feed/drawer/{id}/": [f"/api/v1/feed/drawer/{one['hers washi'].pk}/"],
        "/feed/reports/": [""],
        "/feed/tags/": ["", "?mine=true", "?q=tag"],
        "/feed/tags/{name}/": ["/api/v1/feed/tags/tag1/"],
        "/home/": [""],
        "/journal/changes/": [""],
        "/journal/made/": ["?handle=ana", "?handle=ana&kind=sticker"],
        "/journal/made/shown/": [""],
        "/journal/made/taken/": [""],
        "/journal/pages/": [f"?keys={PAGE}"],
        "/journal/pages/{key}/": [f"/api/v1/journal/pages/{PAGE}/"],
        "/journal/pictures/": [
            "?names=" + ",".join(Picture.objects.values_list("key", flat=True)[:20])
        ],
        "/journal/recordings/{page}/": [f"/api/v1/journal/recordings/{PAGE}/"],
        "/journal/shown/{id}/": [],  # asked for one post at a time (tests/test_journal.py)
        "/journal/shown/{id}/recordings/{at}/": [],
        "/journal/times/": [""],
        "/live/": ["", "?state=recent", "?limit=20"],
        "/live/{id}/": [f"/api/v1/live/{hoard.session.pk}/"],
        "/live/{id}/video/": [],  # one of the maker's own
        "/live/mine/": ["", "?state=now"],
        "/live/planned/": [""],
        "/live/videos/": [""],
        "/modules/": [""],
        "/notifications/": ["", "?unread=true", "?about=reactions", "?about=comments"],
        "/notifications/settings/": [""],
        "/notifications/unread-count/": [""],
        "/notifications/writing/": [""],
        "/people/": ["", "?q=k", "?q=ana&limit=50"],
        "/people/circles/": [""],
        "/people/circles/{id}/": [f"/api/v1/people/circles/{hoard.circle.pk}/"],
        "/people/door/{id}/": [f"/api/v1/people/door/{one['hers'].pk}/"],
        "/people/guests/{item}/": [
            f"/api/v1/people/guests/{one['mine'].pk}/{way}" for way in ("", "?q=k", "?offset=50")
        ],
        "/pro/": [""],
        "/public/items/{id}/": [f"/api/v1/public/items/{one['hers'].pk}/"],
        "/sound/cloud/": ["", f"?after={uuid.UUID(int=1 << 127)}"],
        "/sound/cloud/{kind}/{about}/": ["/api/v1/sound/cloud/live/one/"],
        "/sound/handovers/": [f"?rooms={hoard.me.pk}"],
        "/sound/handovers/{id}/": [
            f"/api/v1/sound/handovers/{Handover.objects.filter(owner=hoard.me)[0].pk}/"
        ],
        "/sound/heard/{creation}/": [f"/api/v1/sound/heard/{one['hers'].pk}/"],
        "/sound/room/": [""],
        "/sound/shares/": ["", "?after=100"],
        "/stats/": ["", f"?{days}"],
        "/stats/book/": [f"?{year}", f"?{year}&limit=5"],
        "/users/me/": [""],
        "/users/me/profile/": [""],
        "/video/cloud/": ["", f"?after={uuid.UUID(int=1 << 127)}"],
        "/video/cloud/{take}/": [f"/api/v1/video/cloud/{uuid.UUID(int=1)}/"],
    }


def _asked(hoard: Hoard) -> list[str]:
    web = ["/u/journal/ana/", *(f"/u/journal/ana/?show={tab}" for tab in ("digital", "drawer"))]
    return [
        *(
            way if way.startswith("/api") else f"/api/v1{path}{way}"
            for path, ways in _ways(hoard).items()
            for way in ways
        ),
        *web,
        *(f"/s/{hoard.one[which].pk}/" for which in ("hers", "hers washi")),
    ]


def _look(client: Any, url: str) -> tuple[int, Any]:
    cache.clear()
    with CaptureQueriesContext(connection) as queries:
        answer = client.get(url)
    assert answer.status_code == 200, (url, answer.content[:300])
    return len(queries), answer


@pytest.fixture
def hoard(settings) -> Hoard:
    settings.PRO_FOR_SALE = False
    return Hoard()


def test_every_way_to_ask_is_in_here(hoard):
    hoard.more(1)
    paths = re.split(r"\n  (?=/api/v1)", SPEC.read_text().split("\ncomponents:")[0])[1:]
    got = {
        path.split(":")[0].removeprefix("/api/v1") for path in paths if "\n    get:\n" in f"{path}"
    }
    assert set(_ways(hoard)) == got


def test_queries_dont_grow_with_what_there_is(hoard):
    client = APIClient()
    client.force_authenticate(hoard.me)
    hoard.more(4)
    few = {url: _look(client if "/api" in url else Client(), url)[0] for url in _asked(hoard)}
    hoard.more(30)
    for url, queries in few.items():
        now, _answer = _look(client if "/api" in url else Client(), url)
        assert now <= queries, f"{url}: {queries} queries, and {now} with more of everything"


def test_a_list_is_given_by_the_page(hoard):
    client = APIClient()
    client.force_authenticate(hoard.me)
    hoard.more(120)
    for url in _asked(hoard):
        if "/api" not in url:
            continue
        _queries, answer = _look(client, url)
        found = answer.json()
        rows = found
        if isinstance(found, dict):
            rows = found.get("results", found.get("rows", []))
        # A book is a whole year, unless it's asked for bit by bit.
        assert len(rows) <= 100 or "/stats/book/" in url, f"{url} gave {len(rows)} at once"
        if "/collection/copy/" in url:
            assert len(found["items"]) <= 200, f"{url} gave {len(found['items'])} items"


def test_the_web_page_of_something_with_hundreds(hoard):
    """Its photos by the page; long lists open with a tap."""
    hoard.more(60)
    url = f"/s/{hoard.one['hers'].pk}/"
    first = Client().get(url).content.decode()
    assert first.count('class="print"') == 24
    assert "1 of 3" in first
    assert "?page=2#photos" in first
    assert "+108 more" in first  # 120 things it was made with, 12 of them in sight
    last = Client().get(f"{url}?page=3").content.decode()
    assert last.count('class="print"') == 61 - 48
    assert "?page=2#photos" in last
    assert "?page=4" not in last
    # A page that isn't there is the last one, not an error.
    assert "3 of 3" in Client().get(f"{url}?page=99").content.decode()

    washi = Client().get(f"/s/{hoard.one['hers washi'].pk}/").content.decode()
    assert washi.count("<details>") == 0
    Lot.objects.bulk_create(Lot(item=hoard.one["hers washi"], units=1) for _ in range(20))
    assert "+10 more" in Client().get(f"/s/{hoard.one['hers washi'].pk}/").content.decode()


def test_a_card_knows_how_many_photos_there_are(hoard):
    client = APIClient()
    client.force_authenticate(hoard.me)
    hoard.more(30)
    cards = {}
    for page in ("", "?author=ana&page_size=100"):  # all of hers were shared at the same time
        for card in client.get(f"/api/v1/feed/{page}").json()["results"]:
            cards[card["id"]] = card
    card = cards[str(hoard.one["hers"].pk)]
    assert (len(card["photos"]), card["photo_count"]) == (12, 31)
    opened = client.get(f"/api/v1/feed/{card['id']}/").json()
    assert (len(opened["photos"]), opened["photo_count"]) == (31, 31)
    assert len(opened["materials"]) == 60
