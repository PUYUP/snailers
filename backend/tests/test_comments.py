"""Comments: saying something about what others made, answering, and who sees what of it."""

import datetime as dt
import uuid
from typing import Any
from unittest import mock

import pytest
from django.core import mail
from django.core.files.storage import default_storage
from django.utils import timezone
from rest_framework.settings import api_settings
from rest_framework.test import APIClient

from apps.collection import services as collection
from apps.collection.models import Item
from apps.comments import services
from apps.comments.models import Comment, CommentLike, CommentPhoto
from apps.feed import services as feed
from apps.feed.models import Report
from apps.notifications.models import Device, Notification
from apps.users.models import User
from tests.device import uploaded
from tests.test_auth_flow import PASSWORD
from tests.test_feed import COLLECTION, FEED, call, client_for, creation, png
from tests.test_notifications import NOTIFICATIONS, inbox

pytestmark = pytest.mark.django_db
COMMENTS = f"{FEED}/comments"


@pytest.fixture
def ana(db) -> APIClient:
    return client_for("ana@example.com", "ana", name="Ana")


@pytest.fixture
def budi(db) -> APIClient:
    return client_for("budi@example.com", "budi", name="Budi")


@pytest.fixture
def cici(db) -> APIClient:
    return client_for("cici@example.com", "cici", name="Cici")


@pytest.fixture
def page(ana) -> str:
    return creation(ana, "Autumn page")["id"]


def say(client: APIClient, item: str, text: str = "", status: int = 201, **more: Any) -> Any:
    return call(client, "post", f"{FEED}/{item}/comments/", {"text": text, **more}, status)


def comments(client: APIClient, item: str, query: str = "", status: int = 200) -> Any:
    return call(client, "get", f"{FEED}/{item}/comments/{query}", status=status)


def texts(client: APIClient, item: str, query: str = "") -> list[str]:
    return [one["text"] for one in comments(client, item, query)["results"]]


def later(minutes: float) -> Any:
    return mock.patch(
        "django.utils.timezone.now", return_value=timezone.now() + dt.timedelta(minutes=minutes)
    )


# -------------------------------------------------------------------------- saying ----


def test_a_conversation_from_beginning_to_end(ana, budi, cici, page):
    first = say(budi, page, "  Those leaves!\r\n\r\n\r\nHow did you do that?  ")
    assert first["text"] == "Those leaves!\n\nHow did you do that?"
    assert (first["mine"], first["by_maker"], first["parent_id"]) == (True, False, None)
    assert first["author"] == {"handle": "budi", "name": "Budi", "avatar": None}
    answer = say(ana, page, "With a wet brush", parent_id=first["id"])
    assert (answer["parent_id"], answer["by_maker"]) == (first["id"], True)
    deeper = say(budi, page, "I'll try!", parent_id=answer["id"])
    say(cici, page, "Me too", parent_id=answer["id"])

    seen = comments(cici, page)
    assert [one["text"] for one in seen["results"]] == [first["text"]]
    assert (seen["results"][0]["reply_count"], seen["hidden_count"]) == (1, 0)
    [reply] = seen["replies"]
    assert (reply["id"], reply["reply_count"], reply["mine"]) == (answer["id"], 2, False)
    # A conversation is read from its beginning.
    assert texts(cici, page, f"?parent={answer['id']}") == ["I'll try!", "Me too"]

    thread = call(cici, "get", f"{COMMENTS}/{deeper['id']}/")
    assert [one["id"] for one in thread["above"]] == [first["id"], answer["id"]]
    assert (thread["comment"]["id"], thread["item_id"]) == (deeper["id"], page)
    # Next to the bubble of a card: what's said about it, without the answers.
    assert call(cici, "get", f"{FEED}/{page}/")["comment_count"] == 1
    assert call(cici, "get", f"{FEED}/")["results"][0]["comment_count"] == 1


@pytest.mark.parametrize(
    "text", ["", "  \n ", "\u200b", "\u202e\u202c", "x" * 501, "🐌" * 501, "x" * 3000]
)
def test_nothing_or_too_much(budi, page, text):
    assert say(budi, page, text, status=400)
    assert not Comment.objects.exists()


def test_what_a_text_can_hold(budi, page):
    assert say(budi, page, "🐌" * 500)["text"] == "🐌" * 500
    # Emoji made of several, and what would write the rest of the line backwards.
    assert say(budi, page, "👩‍🎨 \u202eabc")["text"] == "👩‍🎨 abc"


def test_photos_go_along_and_go_away(ana, budi, page, django_capture_on_commit_callbacks):
    tokens = [uploaded(budi, png((300, 200))) for _ in range(2)]
    said = say(budi, page, photos=tokens)
    assert (said["text"], len(said["photos"])) == ("", 2)
    assert said["photos"][0]["aspect_ratio"] == 1.5
    assert APIClient().get(said["photos"][0]["image"]).status_code == 200
    names = [
        name for both in CommentPhoto.objects.values_list("image", "thumbnail") for name in both
    ]
    assert len(names) == 4
    assert all(name.startswith("comments/") for name in names)
    say(budi, page, photos=["x"] * 5, status=400)
    say(budi, page, photos=["x"], status=400)
    say(ana, page, photos=[uploaded(budi, png())], status=400)  # not hers
    with django_capture_on_commit_callbacks(execute=True):
        call(budi, "delete", f"{COMMENTS}/{said['id']}/", status=204)
    assert not any(default_storage.exists(name) for name in names)


def test_a_photo_doesnt_stay_when_the_comment_isnt_said(budi, page):
    token = uploaded(budi, png())
    say(budi, page, "x", parent_id=str(uuid.uuid4()), photos=[token], status=404)
    assert default_storage.listdir("comments")[1] == []


def test_sent_twice_is_said_once(ana, budi, page):
    mine = str(uuid.uuid7())
    assert say(budi, page, "Hello", id=mine)["id"] == mine
    assert say(budi, page, "Hello", id=mine)["id"] == mine
    say(ana, page, "Hello", id=mine, status=409)
    assert Comment.objects.count() == 1


def test_only_about_what_they_can_open(ana, budi, page):
    private = creation(ana, "Private", visibility="private")["id"]
    washi = call(
        ana,
        "post",
        f"{COLLECTION}/items/",
        {"kind": "consumable", "name": "Washi", "visibility": "public"},
        201,
    )["id"]
    for item in (private, washi, str(uuid.uuid4())):
        say(budi, item, "Hi", status=404)
        comments(budi, item, status=404)
    say(ana, private, "To myself")
    said = say(budi, page, "Hi")["id"]
    call(ana, "patch", f"{COLLECTION}/items/{page}/", {"visibility": "private"})
    comments(budi, page, status=404)
    call(budi, "get", f"{COMMENTS}/{said}/", status=404)
    call(budi, "post", f"{COMMENTS}/{said}/like/", status=404)
    assert texts(ana, page) == ["Hi"]
    # A reply has to be to something about the same creation.
    other = creation(ana, "Another")["id"]
    say(ana, other, "Hi", parent_id=said, status=404)


def test_as_deep_as_it_gets(ana, budi, page, monkeypatch):
    monkeypatch.setattr(services, "DEEPEST", 3)
    above = None
    for number in range(6):
        above = say(budi, page, str(number), parent_id=above)["id"]
    paths = [one.path for one in Comment.objects.order_by("created_at")]
    assert [len(path) for path in paths] == [0, 1, 2, 3, 3, 3]
    assert paths[-1] == paths[3]


# --------------------------------------------------------------------------- order ----


def test_the_best_or_the_newest_first(ana, budi, cici, page):
    old, liked, answered = (say(budi, page, text)["id"] for text in ("old", "liked", "answered"))
    say(budi, page, "new")
    assert texts(budi, page) == ["new", "answered", "liked", "old"]
    call(cici, "post", f"{COMMENTS}/{liked}/like/")
    say(cici, page, "yes", parent_id=answered)
    assert texts(budi, page) == ["answered", "liked", "new", "old"]
    assert texts(budi, page, "?sort=recent") == ["new", "answered", "liked", "old"]
    comments(budi, page, "?sort=worst", status=400)
    comments(budi, page, "?parent=x", status=400)
    comments(budi, page, f"?parent={uuid.uuid4()}", status=404)

    call(budi, "post", f"{COMMENTS}/{old}/pin/", status=403)
    assert call(ana, "post", f"{COMMENTS}/{old}/pin/")["pinned"] is True
    assert texts(budi, page)[0] == "old"
    call(ana, "post", f"{COMMENTS}/{liked}/pin/")  # one at a time
    assert texts(budi, page) == ["liked", "answered", "new", "old"]
    assert [one["pinned"] for one in comments(budi, page)["results"]] == [True] + [False] * 3
    call(ana, "delete", f"{COMMENTS}/{liked}/pin/")
    assert texts(budi, page)[0] == "answered"
    reply = Comment.objects.get(text="yes")
    call(ana, "post", f"{COMMENTS}/{reply.pk}/pin/", status=400)


def test_hundreds_come_by_the_page(ana, budi, page):
    item = Item.objects.get(pk=page)
    Comment.objects.bulk_create(
        Comment(item=item, author=budi.user, text=str(n), rank=n) for n in range(130)
    )
    found, url = [], f"{FEED}/{page}/comments/?page_size=50"
    while url:
        answer = call(ana, "get", url)
        found += [one["text"] for one in answer["results"]]
        url = answer["next"]
    assert found == [str(n) for n in reversed(range(130))]


def test_likes(ana, budi, page, django_capture_on_commit_callbacks):
    said = say(budi, page, "So\nneat")["id"]
    for _ in range(2):  # twice is once
        answer = call(ana, "post", f"{COMMENTS}/{said}/like/")
        assert answer == {"like_count": 1, "liked": True}
    assert comments(budi, page)["results"][0]["liked"] is False
    assert inbox(budi) == ["Ana liked your comment: “So neat”"]
    assert call(ana, "delete", f"{COMMENTS}/{said}/like/") == {"like_count": 0, "liked": False}
    assert inbox(budi) == []
    call(budi, "post", f"{COMMENTS}/{said}/like/")
    assert inbox(budi) == []


# ------------------------------------------------------------------- changing one's ----


def test_changed_for_a_quarter_of_an_hour(ana, budi, page):
    said = say(budi, page, "Lovley @ana")
    assert said["editable_until"] is not None
    assert comments(ana, page)["results"][0]["editable_until"] is None
    url = f"{COMMENTS}/{said['id']}/"
    call(ana, "patch", url, {"text": "Ugly"}, 403)
    call(budi, "patch", url, {"text": " "}, 400)
    changed = call(budi, "patch", url, {"text": "Lovely"})
    assert (changed["text"], changed["mentions"]) == ("Lovely", [])
    assert changed["edited_at"] is not None
    Comment.objects.update(created_at=timezone.now() - dt.timedelta(minutes=16))
    assert comments(budi, page)["results"][0]["editable_until"] is None
    call(budi, "patch", url, {"text": "Too late"}, 400)


def test_taking_back_leaves_a_place_while_there_are_answers(ana, budi, cici, page):
    first = say(budi, page, "First")["id"]
    second = say(ana, page, "Second", parent_id=first)["id"]
    third = say(cici, page, "Third", parent_id=second)["id"]
    call(ana, "post", f"{COMMENTS}/{first}/like/")
    call(cici, "delete", f"{COMMENTS}/{first}/", status=403)

    call(budi, "delete", f"{COMMENTS}/{first}/", status=204)
    [place] = comments(cici, page)["results"]
    assert (place["deleted"], place["text"], place["like_count"]) == (True, "", 0)
    assert place["author"] == {"handle": None, "name": "Someone", "avatar": None}
    assert (place["mine"], place["reply_count"]) == (False, 1)
    assert inbox(ana) == ["Cici replied to you: “Third”"]  # nothing about what's gone
    # Nothing to like there, nor to answer.
    call(cici, "post", f"{COMMENTS}/{first}/like/", status=404)
    say(cici, page, "Hm", parent_id=first, status=404)

    call(ana, "delete", f"{COMMENTS}/{second}/", status=204)
    assert Comment.objects.count() == 3
    call(cici, "delete", f"{COMMENTS}/{third}/", status=204)
    assert not Comment.objects.exists()  # the last one takes the places above along


# ----------------------------------------------------------------------- the maker ----


def test_hidden_by_the_maker(ana, budi, cici, page):
    said = say(budi, page, "Buy cheap pens")["id"]
    reply = say(cici, page, "No, thanks @budi", parent_id=said)["id"]
    say(cici, page, "Nice")
    call(cici, "post", f"{COMMENTS}/{said}/hide/", status=403)
    assert call(ana, "post", f"{COMMENTS}/{said}/hide/")["hidden"] is True

    assert texts(cici, page) == ["Nice"]
    call(cici, "get", f"{COMMENTS}/{said}/", status=404)
    say(cici, page, "And", parent_id=said, status=404)
    assert call(cici, "get", f"{FEED}/{page}/")["comment_count"] == 1
    # Whoever wrote it isn't told, and sees no difference.
    assert texts(budi, page) == ["Buy cheap pens", "Nice"]
    mine = comments(budi, page)["results"][0]
    assert (mine["hidden"], mine["reply_count"]) == (False, 0)
    comments(budi, page, "?hidden=true", status=403)
    # The maker finds it apart from the others, with what's under it.
    seen = comments(ana, page)
    assert ([one["text"] for one in seen["results"]], seen["hidden_count"]) == (["Nice"], 1)
    assert texts(ana, page, "?hidden=true") == ["Buy cheap pens"]
    assert texts(ana, page, f"?parent={said}") == ["No, thanks @budi"]

    # Something under it that was hidden as well stays so.
    call(ana, "post", f"{COMMENTS}/{reply}/hide/")
    assert call(ana, "delete", f"{COMMENTS}/{said}/hide/")["hidden"] is False
    assert texts(budi, page, f"?parent={said}") == []
    call(ana, "delete", f"{COMMENTS}/{reply}/hide/")
    assert texts(budi, page, f"?parent={said}") == ["No, thanks @budi"]
    own = say(ana, page, "Mine")["id"]
    call(ana, "post", f"{COMMENTS}/{own}/hide/", status=400)


def test_who_may_comment(ana, budi, cici, page):
    def may(client: APIClient) -> tuple[bool, str]:
        card = call(client, "get", f"{FEED}/{page}/")
        said = client.post(f"{FEED}/{page}/comments/", {"text": "Hi"}, format="json")
        assert (said.status_code == 201) is card["can_comment"]
        return card["can_comment"], card["who_comments"]

    assert may(budi) == (True, "everyone")
    profile = call(ana, "patch", "/api/v1/users/me/profile/", {"who_comments": "followers"})
    assert profile["who_comments"] == "followers"
    assert may(budi) == (False, "followers")
    assert may(ana) == (True, "followers")
    call(budi, "post", f"{FEED}/authors/ana/follow/")
    assert may(budi) == (True, "followers")

    # Something else for this one.
    call(budi, "put", f"{FEED}/{page}/comments/who/", {"who_comments": "nobody"}, 404)
    call(ana, "put", f"{FEED}/{page}/comments/who/", {"who_comments": "friends"}, 400)
    chosen = call(ana, "put", f"{FEED}/{page}/comments/who/", {"who_comments": "following"})
    assert chosen == {"who_comments": "following"}
    assert (may(budi), may(cici)) == ((False, "following"), (False, "following"))
    call(ana, "post", f"{FEED}/authors/cici/follow/")
    assert may(cici) == (True, "following")
    call(ana, "put", f"{FEED}/{page}/comments/who/", {"who_comments": "nobody"})
    assert (may(cici)[0], may(ana)[0]) == (False, True)
    assert "Hi" in texts(budi, page)  # what's there stays


# ----------------------------------------------------------------- one another, not ----


def test_blocked_people_dont_meet(ana, budi, cici, page):
    said = say(budi, page, "Hi from Budi")["id"]
    say(cici, page, "Me too", parent_id=said)
    call(cici, "post", f"{FEED}/authors/budi/block/", status=204)
    assert (texts(cici, page), texts(ana, page)) == ([], ["Hi from Budi"])
    assert call(cici, "get", f"{FEED}/{page}/")["comment_count"] == 0
    call(cici, "get", f"{COMMENTS}/{said}/", status=404)
    seen = comments(budi, page)
    assert (seen["results"][0]["reply_count"], seen["replies"]) == (0, [])
    # A mention doesn't get around it.
    assert say(budi, page, "Hey @cici, @ana")["mentions"] == ["ana"]
    assert not Notification.objects.filter(recipient=cici.user).exists()


def test_reported_and_judged(ana, budi, cici, page, settings, django_capture_on_commit_callbacks):
    settings.SUPPORT_EMAIL = "help@example.com"
    boss = User.objects.create_superuser(email="boss@example.com", password=PASSWORD)
    said = say(budi, page, "Something\nugly")["id"]
    say(ana, page, "Hey", parent_id=said)
    call(budi, "post", f"{COMMENTS}/{said}/report/", {"reason": "spam"}, 400)
    with django_capture_on_commit_callbacks(execute=True):
        call(cici, "post", f"{COMMENTS}/{said}/report/", {"reason": "harassment"}, 204)
    [letter] = mail.outbox
    assert letter.subject == "[snailog] A comment was reported: harassment"
    assert "ugly" not in letter.body
    assert (texts(cici, page), texts(ana, page)) == ([], ["Something\nugly"])
    [sent] = call(cici, "get", f"{FEED}/reports/")["results"]
    assert (sent["about"], sent["subject"], sent["handle"], sent["state"]) == (
        "comment",
        "Something ugly",
        "budi",
        "open",
    )
    call(ana, "post", f"{COMMENTS}/{said}/report/", {"reason": "spam"}, 204)

    report = Report.objects.filter(user=cici.user).get()
    feed.act_on([report], boss)
    assert texts(ana, page) == []
    assert texts(budi, page) == []
    assert Comment.objects.get(text="Hey").covered
    budi.user.refresh_from_db()
    assert budi.user.is_active
    assert inbox(budi)[0] == (
        "Your comment on “Autumn page” was removed by a moderator: Harassment or hate"
    )
    assert not Report.objects.filter(resolved_at=None).exists()  # Ana's as well
    services.put_back(Comment.objects.get(pk=said))
    assert texts(budi, page) == ["Something\nugly"]
    assert not Comment.objects.get(text="Hey").covered


def test_a_report_outlives_the_comment(ana, budi, cici, page, client):
    said = say(budi, page, "Something ugly")["id"]
    call(cici, "post", f"{COMMENTS}/{said}/report/", {"reason": "harassment"}, 204)
    call(budi, "delete", f"{COMMENTS}/{said}/", status=204)
    # And one about the person himself is another matter.
    call(cici, "post", f"{FEED}/authors/budi/report/", {"reason": "spam"}, 204)
    report = Report.objects.get(reason="harassment")
    assert (report.comment, report.said) == (None, "Something ugly")
    [_, sent] = call(cici, "get", f"{FEED}/reports/")["results"]
    assert (sent["about"], sent["subject"]) == ("comment", "Something ugly")

    boss = User.objects.create_superuser(email="boss@example.com", password=PASSWORD)
    client.force_login(boss)
    shown = client.get(f"/admin/feed/report/{report.pk}/change/").content.decode()
    assert "Something ugly" in shown
    assert "(taken back since)" in shown
    feed.act_on([report], boss)
    budi.user.refresh_from_db()
    assert budi.user.is_active  # nothing to take down, and nobody to suspend for it
    assert Report.objects.get(reason="spam").resolved_at is None
    report.refresh_from_db()
    assert report.outcome == Report.Outcome.REMOVED


def test_a_suspended_person_has_nothing_to_say(ana, budi, page):
    say(budi, page, "Hi")
    feed.suspend(budi.user)
    assert texts(ana, page) == []
    assert call(ana, "get", f"{FEED}/{page}/")["comment_count"] == 0


# ------------------------------------------------------------------------- hearing ----


def test_each_hears_of_it_once(ana, budi, cici, page):
    first = say(budi, page, "Look, @cici and @CICI. @nobody @ana!")
    assert first["mentions"] == ["cici", "ana"]
    assert inbox(ana) == ["Budi commented on “Autumn page”: “Look, @cici and @CICI. @nobody @ana!”"]
    assert inbox(cici) == ["Budi mentioned you: “Look, @cici and @CICI. @nobody @ana!”"]
    say(ana, page, "Thanks @budi", parent_id=first["id"])
    assert inbox(budi) == ["Ana replied to you: “Thanks @budi”"]
    say(cici, page, photos=[uploaded(cici, png())], parent_id=first["id"])
    assert inbox(budi)[0] == "Cici replied to you: 📷"
    assert len(inbox(ana)) == 1  # not of what others tell each other
    say(ana, page, "@ana to myself")
    assert len(inbox(ana)) == 1

    [entry] = call(ana, "get", f"{NOTIFICATIONS}/?about=comments")["results"]
    assert (entry["type"], entry["item_id"], entry["comment_id"]) == (
        "commented",
        page,
        first["id"],
    )
    assert call(ana, "get", f"{NOTIFICATIONS}/?about=reactions")["results"] == []


def test_long_words_are_cut_short_in_the_inbox(ana, budi, page):
    say(budi, page, "word " * 80)
    [text] = inbox(ana)
    assert text.endswith("word…”")
    assert len(text) < 200


def test_a_mention_where_they_cant_go_isnt_told(ana, budi, page):
    private = creation(ana, "Private", visibility="private")["id"]
    say(ana, private, "@budi")
    assert inbox(budi) == []
    call(budi, "post", f"{FEED}/{page}/hide/", status=204)
    say(ana, page, "@budi")
    assert inbox(budi) == []


def test_what_reaches_the_phone(ana, budi, page, django_capture_on_commit_callbacks):
    Device.objects.create(user=ana.user, token="a", platform="android", app="journaling")
    with (
        mock.patch("apps.notifications.push.is_configured", return_value=True),
        mock.patch("apps.notifications.push.send") as send,
    ):
        with django_capture_on_commit_callbacks(execute=True):
            said = say(budi, page, "So good")
        told = send.call_args.kwargs
        assert (told["title"], told["body"]) == ("Budi commented on “Autumn page”", "So good")
        assert (told["tag"], told["channel"]) == (f"commented-{page}", "comments")
        assert (told["data"]["comment_id"], told["data"]["item_id"]) == (said["id"], page)
        send.reset_mock()
        call(ana, "patch", f"{NOTIFICATIONS}/settings/", {"comments": False})
        with django_capture_on_commit_callbacks(execute=True):
            say(budi, page, "And again")
        send.assert_not_called()
    assert len(inbox(ana)) == 2


def test_whom_to_mention(ana, budi, cici, page):
    def found(query: str = "") -> list[str]:
        people = call(budi, "get", f"{FEED}/{page}/comments/people/{query}")
        return [one["handle"] for one in people]

    dodi = client_for("dodi@example.com", "dodi", name="Dodi Ananda")
    client_for("anabel@example.com", "anabel", name="Bel")
    client_for("nameless@example.com")
    assert found() == ["ana"]  # whose page it is
    say(cici, page, "Hi")
    call(budi, "post", f"{FEED}/authors/dodi/follow/")
    assert found() == ["ana", "cici", "dodi"]
    assert found("?q=@An") == ["ana", "dodi", "anabel"]  # those they know first
    assert found("?q=zz") == []
    call(dodi, "post", f"{FEED}/authors/budi/block/", status=204)
    assert found("?q=do") == []
    for number in range(12):
        client_for(f"p{number}@example.com", f"pen{number}")
    assert len(found("?q=pen")) == 8


# ------------------------------------------------------------------------- goodbye ----


def test_leaving_takes_ones_words_along(ana, budi, cici, page, django_capture_on_commit_callbacks):
    his = creation(budi, "His page")["id"]
    say(ana, his, "About his", photos=[uploaded(ana, png())])
    answered = say(budi, page, "Answered", photos=[uploaded(budi, png())])["id"]
    say(cici, page, "The answer", parent_id=answered)
    alone = say(budi, page, "Alone")["id"]
    call(cici, "post", f"{COMMENTS}/{alone}/like/")
    files = [*CommentPhoto.objects.values_list("image", flat=True)]
    with django_capture_on_commit_callbacks(execute=True):
        call(budi, "post", "/api/v1/users/me/delete/", {"password": PASSWORD}, 204)
    assert not any(default_storage.exists(name) for name in files)
    assert [(one.text, one.author_id) for one in Comment.objects.order_by("created_at")] == [
        ("", None),
        ("The answer", cici.user.pk),
    ]
    assert not CommentLike.objects.exists()
    [place] = comments(ana, page)["results"]
    assert (place["deleted"], place["reply_count"]) == (True, 1)


def test_what_goes_with_a_creation_that_was_taken_down(ana, budi, page):
    say(budi, page, "Hi")
    boss = User.objects.create_superuser(email="boss@example.com", password=PASSWORD)
    collection.take_down(Item.objects.get(pk=page), boss, reason="spam")
    comments(budi, page, status=404)


def test_not_more_than_someone_can_say(ana, budi, page, settings, monkeypatch):
    from rest_framework.throttling import SimpleRateThrottle, UserRateThrottle

    monkeypatch.setitem(SimpleRateThrottle.THROTTLE_RATES, "comments", "3/min")
    assert api_settings.DEFAULT_THROTTLE_CLASSES == []
    assert UserRateThrottle.scope == "user"
    for _ in range(3):
        say(budi, page, "Hi")
    say(budi, page, "Hi", status=429)
    assert len(comments(budi, page)["results"]) == 3  # reading isn't counted
    say(ana, page, "Hi")


def test_what_they_said_is_in_their_export(ana, budi, page):
    say(budi, page, "So good", photos=[uploaded(budi, png())])
    said = call(budi, "get", "/api/v1/export/?after=comments.")
    assert said["rows"][0][:3] == ["Autumn page", "@ana", "So good"]
    photos = call(budi, "get", "/api/v1/export/?after=comment_photos.")
    assert photos["files"][0]["path"].startswith("photos/Autumn page/comment-1-")
    assert call(ana, "get", "/api/v1/export/?after=comments.")["rows"] == []
