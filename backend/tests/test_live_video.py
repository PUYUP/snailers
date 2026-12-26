"""The short video of a finished live session."""

import datetime as dt
import io

import av
import pytest
from django.core.files.storage import default_storage
from django.utils import timezone
from PIL import Image

from apps.live import film, videos
from apps.live.models import LiveSession, LiveVideo, VideoUse
from apps.pro.models import Membership
from apps.users.models import User
from tests.device import uploaded
from tests.test_feed import call, client_for
from tests.test_live import LIVE, photo, start


@pytest.fixture
def quick(monkeypatch):
    """A few small frames: what's drawn is the same, only less of it."""
    monkeypatch.setattr(film, "FPS", 4)


@pytest.fixture
def ana(db):
    return client_for("ana@example.com", "ana", name="Ana")


def finished(client, *notes: str) -> str:
    session = start(client, "Tuesday page 🎄")
    for note in notes:
        client.post(
            f"{LIVE}/{session['id']}/updates/",
            {"photo": uploaded(client, photo()), "note": note},
            format="json",
        )
    call(client, "post", f"{LIVE}/{session['id']}/finish/")
    return f"{LIVE}/{session['id']}"


@pytest.mark.django_db
def test_the_maker_gets_a_video_of_the_photos(ana, quick, django_capture_on_commit_callbacks):
    url = finished(ana, "Paper first", "", "Done!")
    assert call(ana, "get", f"{url}/video/") == {"state": "none", "url": None}
    with django_capture_on_commit_callbacks(execute=True):
        assert call(ana, "post", f"{url}/video/")["state"] == "making"
    ready = call(ana, "get", f"{url}/video/")
    assert ready["state"] == "ready"
    movie = b"".join(ana.get(ready["url"]).streaming_content)
    with av.open(io.BytesIO(movie)) as file:
        stream = file.streams.video[0]
        assert (stream.codec_context.width, stream.codec_context.height) == (1080, 1920)
        assert stream.codec_context.name == "h264"
        # Opening, three photos, ending.
        seconds = float((stream.duration or 0) * (stream.time_base or 0))
        assert seconds == pytest.approx(film.OPENING + 3 * film.LONGEST_SHOT + film.ENDING, abs=0.8)
    assert movie.index(b"moov") < movie.index(b"mdat")  # plays before it is all there

    # Asking again gives the same one; another name makes another video of it.
    name = str(LiveVideo.objects.get().file.name)
    assert call(ana, "post", f"{url}/video/")["url"] == ready["url"]
    session = LiveSession.objects.get()
    session.creation.name = "Wednesday page"
    session.creation.save()
    assert call(ana, "get", f"{url}/video/")["state"] == "none"
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "post", f"{url}/video/")
    assert not default_storage.exists(name)

    # Its file goes with the session.
    name = str(LiveVideo.objects.get().file.name)
    with django_capture_on_commit_callbacks(execute=True):
        session.delete()
    assert not default_storage.exists(name)


@pytest.mark.django_db
def test_only_the_maker_and_only_afterwards(ana, quick):
    live = start(client_for("cici@example.com", "cici"), "Mine")
    call(ana, "post", f"{LIVE}/{live['id']}/video/", status=403)
    mine = start(ana)
    call(ana, "post", f"{LIVE}/{mine['id']}/video/", status=400)  # still going
    call(ana, "post", f"{LIVE}/{mine['id']}/finish/")
    call(ana, "post", f"{LIVE}/{mine['id']}/video/", status=400)  # no photos


@pytest.mark.django_db
def test_one_that_went_wrong_can_be_asked_for_again(
    ana, quick, monkeypatch, django_capture_on_commit_callbacks
):
    url = finished(ana, "One")
    with monkeypatch.context() as broken:
        broken.setattr(film, "render", lambda story: 1 / 0)
        with django_capture_on_commit_callbacks(execute=True):
            call(ana, "post", f"{url}/video/")
    assert call(ana, "get", f"{url}/video/")["state"] == "failed"
    call(ana, "post", f"{url}/video/")  # nobody picks this one up
    assert call(ana, "get", f"{url}/video/")["state"] == "making"
    LiveVideo.objects.update(asked_at=timezone.now() - videos.GIVEN_UP - dt.timedelta(minutes=1))
    assert call(ana, "get", f"{url}/video/")["state"] == "failed"
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "post", f"{url}/video/")
    assert call(ana, "get", f"{url}/video/")["state"] == "ready"


@pytest.fixture
def filmed(ana, monkeypatch, django_capture_on_commit_callbacks):
    """Asks for a video and has it made (of no pictures); answers the `logo` it was given."""
    logos: list[bool] = []

    def render(story: film.Story) -> bytes:
        logos.append(story.logo)
        return b"movie"

    monkeypatch.setattr(film, "render", render)

    def ask(url: str, status: int = 200) -> bool | None:
        logos.clear()
        with django_capture_on_commit_callbacks(execute=True):
            call(ana, "post", f"{url}/video/", status=status)
        return logos[0] if logos else None

    return ask


def pro(until: dt.timedelta) -> None:
    user = User.objects.get(email="ana@example.com")
    Membership.objects.update_or_create(user=user, defaults={"until": timezone.now() + until})


@pytest.mark.django_db
def test_as_many_as_they_like_while_pro_is_not_on_sale(ana, filmed):
    for _ in range(3):
        assert filmed(finished(ana, "One")) is True
    mine = call(ana, "get", f"{LIVE}/videos/")
    assert (mine["limit"], mine["used"], len(mine["made"])) == (None, 3, 3)


@pytest.mark.django_db
def test_the_free_plan_has_two_a_month(ana, filmed, settings, django_capture_on_commit_callbacks):
    settings.PRO_ON_SALE = True
    first, second, third = (finished(ana, "One") for _ in range(3))
    assert (filmed(first), filmed(second)) == (True, True)
    filmed(third, status=402)
    mine = call(ana, "get", f"{LIVE}/videos/")
    assert (mine["limit"], mine["used"], mine["pro_limit"]) == (2, 2, 30)
    assert [m["session_id"] for m in mine["made"]] == [u.split("/")[-1] for u in (first, second)]
    assert all(m["thumbnail"] for m in mine["made"])
    now = timezone.now()
    renews = dt.datetime.fromisoformat(mine["renews_at"])
    assert renews.day == 1
    assert now < renews <= now + dt.timedelta(days=31)

    # The same session again, with another name: that one was counted already.
    session = LiveSession.objects.get(pk=first.split("/")[-1])
    session.creation.name = "Another name"
    session.creation.save()
    assert filmed(first) is True
    # Throwing one away doesn't give it back.
    with django_capture_on_commit_callbacks(execute=True):
        session.delete()
    filmed(third, status=402)
    assert call(ana, "get", f"{LIVE}/videos/")["made"][0]["thumbnail"] is None

    # Next month there are new ones.
    VideoUse.objects.update(made_at=now.replace(day=1) - dt.timedelta(days=1))
    assert filmed(third) is True


@pytest.mark.django_db
def test_one_that_fails_costs_nothing_and_one_being_made_counts(ana, filmed, monkeypatch, settings):
    settings.PRO_ON_SALE = True
    first, second, third = (finished(ana, "One") for _ in range(3))
    with monkeypatch.context() as broken:
        broken.setattr(film, "render", lambda story: 1 / 0)
        filmed(first)
    assert call(ana, "get", f"{LIVE}/videos/")["used"] == 0
    call(ana, "post", f"{first}/video/")  # on its way
    call(ana, "post", f"{second}/video/")
    assert call(ana, "get", f"{LIVE}/videos/")["used"] == 2
    call(ana, "post", f"{third}/video/", status=402)


@pytest.mark.django_db
def test_pro_has_thirty_without_the_logo(ana, filmed, settings):
    settings.PRO_ON_SALE = True
    url = finished(ana, "One")
    assert filmed(url) is True
    pro(dt.timedelta(days=5))
    assert call(ana, "get", f"{LIVE}/videos/")["limit"] == 30
    assert filmed(url) is False  # made again, without it
    assert call(ana, "get", f"{LIVE}/videos/")["used"] == 1
    # It has run out: the video stays as it was made.
    pro(dt.timedelta(days=-1))
    assert call(ana, "get", f"{url}/video/")["state"] == "ready"
    assert filmed(url) is None
    assert call(ana, "get", f"{LIVE}/videos/")["limit"] == 2


def test_the_logo_is_left_out(monkeypatch):
    monkeypatch.setattr(film, "FPS", 4)
    image = io.BytesIO()
    Image.new("RGB", (80, 60), "teal").save(image, "JPEG")
    shot = film.Shot(image.getvalue(), 0)

    def last(*, logo: bool) -> Image.Image:
        story = film.Story("A", "@ana", (), (shot,), shot.photo, logo=logo)
        *_, end = film._Film(story).frames()
        return end.crop((330, 170, 750, 300))

    assert last(logo=True).tobytes() != last(logo=False).tobytes()


def test_photos_are_spread_and_words_can_be_written():
    assert film.pick(list(range(30)), 4) == [0, 10, 19, 29]
    assert film.pick([1, 2], 4) == [1, 2]
    assert film.writable("  Kartu\n Natal 🎄 é ") == "Kartu Natal é"
    assert [film.elapsed(m) for m in (5, 60, 95)] == ["5 m", "1 h", "1 h 35 m"]
