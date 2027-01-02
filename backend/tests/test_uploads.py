"""Photos on their way in: straight to the storage, then claimed (`apps.core.uploads`)."""

import io
import socket
import time
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from threading import Lock, Thread
from types import SimpleNamespace
from typing import Any
from urllib.parse import parse_qs, urlparse

import pytest
from botocore.config import Config
from django.conf import settings as django_settings
from django.core import signing
from django.core.files.storage import default_storage
from PIL import Image
from rest_framework.exceptions import ValidationError
from storages.backends.s3 import S3Storage

from apps.core import uploads
from apps.users.models import User
from tests.device import UPLOADS, jpeg, put, send, uploaded
from tests.test_feed import COLLECTION, call, client_for, png


@pytest.fixture
def ana(db):
    for name in incoming():  # left by other tests, in the same memory
        default_storage.delete(f"incoming/{name}")
    return client_for("ana@example.com", "ana")


@pytest.fixture
def photos(ana):
    page = call(
        ana, "post", f"{COLLECTION}/items/", {"kind": "creation", "name": "Page"}, status=201
    )
    return f"{COLLECTION}/items/{page['id']}/photos/"


def picture(width: int = 300, height: int = 200, longest: int = 2400, **extra) -> bytes:
    return jpeg(Image.new("RGB", (width, height), "pink"), longest, **extra)


def incoming() -> list[str]:
    try:
        return default_storage.listdir("incoming")[1]
    except FileNotFoundError:
        return []


def test_a_photo_is_claimed_once_and_moves_out_of_the_way(ana, photos):
    token = uploaded(ana, png())
    assert len(incoming()) == 2
    photo = call(ana, "post", photos, {"photo": token, "caption": "hi"}, 201)
    assert photo["aspect_ratio"] == 1.5
    assert incoming() == []
    again = call(ana, "post", photos, {"photo": token}, 400)
    assert again == {"photo": ["The photo didn't arrive. Try again."]}


def test_only_who_uploaded_it_can_claim_it(ana, photos):
    budi = client_for("budi@example.com", "budi")
    call(ana, "post", photos, {"photo": uploaded(budi, png())}, 400)
    call(ana, "post", photos, {"photo": "made-up"}, 400)


def test_an_address_takes_only_what_it_was_made_for(ana):
    full = picture()
    upload = call(ana, "post", UPLOADS, {"size": len(full), "thumbnail_size": 10}, 201)
    assert put(upload["photo_url"], full + b"more") == 403
    assert put(upload["photo_url"], full, "text/html") == 403
    assert put(upload["photo_url"][:-4] + "abc/", full) == 403
    assert incoming() == []
    assert put(upload["photo_url"], full) == 200
    too_big = {"size": uploads.MAX_BYTES + 1, "thumbnail_size": 10}
    call(ana, "post", UPLOADS, too_big, 400)


def test_what_the_phone_should_have_done_is_checked(ana, photos):
    small = picture(longest=640)
    exif = Image.Exif()
    exif[0x8825] = {2: (6.0, 10.0, 0.0), 4: (106.0, 49.0, 0.0)}  # where it was taken
    for full, thumbnail in [
        (b"not an image", small),
        (picture(exif=exif), small),
        (picture(comment=b"hello"), small),
        (picture(3000, 2000, longest=3000), small),
        (picture(200, 300), small),  # another shape
        (picture(), picture(900, 600)),
    ]:
        call(ana, "post", photos, {"photo": send(ana, full, thumbnail)}, 400)
    call(ana, "post", photos, {"photo": send(ana, picture(progressive=True), small)}, 201)


def avatars() -> set[str]:
    there = default_storage.exists("avatars")
    return set(default_storage.listdir("avatars")[1]) if there else set()


def test_an_avatar_is_square(ana, django_capture_on_commit_callbacks):
    avatar = "/api/v1/users/me/profile/avatar/"
    call(ana, "post", avatar, {"photo": uploaded(ana, png())}, 400)
    before = avatars()
    with django_capture_on_commit_callbacks(execute=True):
        call(ana, "post", avatar, {"photo": uploaded(ana, png((300, 300)))})
    assert len(avatars() - before) == 1  # no large one kept


def test_shape_of_a_jpeg():
    assert uploads.jpeg_shape(picture(30, 20)) == (30, 20)
    png_file = io.BytesIO()
    Image.new("RGB", (3, 2)).save(png_file, "PNG")
    assert uploads.jpeg_shape(png_file.getvalue()) is None
    assert uploads.jpeg_shape(b"") is None
    assert uploads.jpeg_shape(picture()[:40]) is None


def test_a_bucket_gives_out_addresses_of_its_own(ana, settings, monkeypatch):
    """Bound to the size and type, and to nothing the app doesn't send."""
    assert isinstance(django_settings.MEDIA_CLIENT_CONFIG, Config)
    bucket = S3Storage(
        bucket_name="photos",
        access_key="id",
        secret_key="secret",
        region_name="auto",
        endpoint_url="https://account.r2.example",
        client_config=django_settings.MEDIA_CLIENT_CONFIG,
    )
    settings.MEDIA_SIGNED_BY_STORAGE = True
    monkeypatch.setattr(uploads, "default_storage", bucket)
    upload = call(ana, "post", UPLOADS, {"size": 1000, "thumbnail_size": 100}, 201)
    address = urlparse(upload["photo_url"])
    assert address.hostname == "account.r2.example"
    assert address.path.startswith("/photos/incoming/")
    query = parse_qs(address.query)
    assert query["X-Amz-SignedHeaders"] == ["content-length;content-type;host"]
    assert query["X-Amz-Expires"] == ["900"]
    assert not [name for name in query if "checksum" in name.lower()]


def test_a_bucket_that_doesnt_answer_is_asked_again():
    """The app waits half a minute: one call that hangs has to fit in there, and the next one."""
    config = django_settings.MEDIA_CLIENT_CONFIG
    assert config.connect_timeout + config.read_timeout < 30 - 4
    asked: list[bytes] = []
    with socket.create_server(("127.0.0.1", 0)) as server:

        def serve() -> None:
            first, _ = server.accept()
            asked.append(first.recv(4096))  # and nothing comes back
            second, _ = server.accept()
            with first, second:
                asked.append(second.recv(4096))
                second.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nthere")

        serving = Thread(target=serve, daemon=True)
        serving.start()
        bucket = S3Storage(
            bucket_name="photos",
            access_key="id",
            secret_key="secret",
            region_name="auto",
            endpoint_url=f"http://127.0.0.1:{server.getsockname()[1]}",
            client_config=config.merge(Config(read_timeout=0.3)),
        )
        answer = bucket.connection.meta.client.get_object(Bucket="photos", Key="a.jpg")
        assert answer["Body"].read() == b"there"
        serving.join(5)
    assert [one.split(b" ")[0] for one in asked] == [b"GET", b"GET"]


class Bucket:
    """One that's far away: each thing it's asked takes a while."""

    bucket_name = "photos"

    def __init__(self) -> None:
        self.files: dict[str, bytes] = {}
        self.busy = self.most = 0
        self.connection = SimpleNamespace(meta=SimpleNamespace(client=self))
        self._lock = Lock()

    @contextmanager
    def _asked(self) -> Iterator[None]:
        with self._lock:
            self.busy += 1
            self.most = max(self.most, self.busy)
        time.sleep(0.02)
        yield
        with self._lock:
            self.busy -= 1

    def get_object(self, *, Key: str, **_: Any) -> dict[str, Any]:  # noqa: N803
        with self._asked():
            file = self.files[Key]
        return {"Body": io.BytesIO(file), "ContentRange": f"bytes 0-9/{len(file)}"}

    def copy_object(self, *, Key: str, CopySource: dict[str, str], **_: Any) -> None:  # noqa: N803
        with self._asked():
            self.files[Key] = self.files[CopySource["Key"]]

    def delete_object(self, *, Key: str, **_: Any) -> None:  # noqa: N803
        with self._asked():
            del self.files[Key]

    def delete(self, name: str) -> None:
        self.delete_object(Key=name)


@pytest.fixture
def bucket(settings, monkeypatch) -> Bucket:
    settings.MEDIA_SIGNED_BY_STORAGE = True
    bucket = Bucket()
    monkeypatch.setattr(uploads, "default_storage", bucket)
    return bucket


def _token(bucket: Bucket, owner: User, full: bytes) -> str:
    small = picture(longest=100)
    key = uuid.uuid4().hex
    for name, file in zip(uploads._incoming(key), (full, small), strict=True):
        bucket.files[name] = file
    told = {"o": str(owner.pk), "k": key, "s": [len(full), len(small)]}
    return signing.dumps(told, salt=uploads._TOKEN)


def test_several_photos_dont_wait_for_each_other(user, bucket):
    tokens = [_token(bucket, user, picture()) for _ in range(4)]
    with uploads.claimed_together(user, tokens, "comments") as stored:
        names = {name for one in stored for name in (one.image, one.thumbnail)}
    assert len(stored) == 4
    assert set(bucket.files) == names  # nothing is left behind
    assert bucket.most > 2


def test_all_of_them_or_none(user, bucket):
    good, bad = (_token(bucket, user, file) for file in (picture(), b"no photo at all"))
    with (
        pytest.raises(ValidationError, match="photo we can read"),
        uploads.claimed_together(user, [good, bad], "comments"),
    ):
        pass
    assert not [name for name in bucket.files if name.startswith("comments/")]
