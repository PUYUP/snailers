"""The short video of a finished live session."""

import datetime as dt
import io

import av
import pytest
from django.core.files.storage import default_storage
from django.utils import timezone

from apps.live import film, videos
from apps.live.models import LiveSession, LiveVideo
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


def test_photos_are_spread_and_words_can_be_written():
    assert film.pick(list(range(30)), 4) == [0, 10, 19, 29]
    assert film.pick([1, 2], 4) == [1, 2]
    assert film.writable("  Kartu\n Natal 🎄 é ") == "Kartu Natal é"
    assert [film.elapsed(m) for m in (5, 60, 95)] == ["5 m", "1 h", "1 h 35 m"]
