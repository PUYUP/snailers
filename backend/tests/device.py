"""What the app does with a photo before and while it leaves the phone."""

import io
from typing import Any

from django.test import Client
from PIL import Image, ImageOps

UPLOADS = "/api/v1/uploads/"


def jpeg(image: Image.Image, longest: int, **extra: Any) -> bytes:
    copy = ImageOps.exif_transpose(image).convert("RGB")
    copy.thumbnail((longest, longest))
    buffer = io.BytesIO()
    copy.save(buffer, "JPEG", **extra)
    return buffer.getvalue()


def put(url: str, content: bytes, content_type: str = "image/jpeg") -> int:
    """As the app does it: to the address alone, not signed in."""
    return Client().put(url, content, content_type=content_type).status_code


def send(client: Any, full: bytes, thumbnail: bytes) -> str:
    """Uploads both and answers the token to claim them with."""
    response = client.post(
        UPLOADS, {"size": len(full), "thumbnail_size": len(thumbnail)}, format="json"
    )
    assert response.status_code == 201, response.content
    upload = response.json()
    assert put(upload["photo_url"], full) == 200
    assert put(upload["thumbnail_url"], thumbnail) == 200
    return upload["photo"]


def uploaded(client: Any, file: Any) -> str:
    with Image.open(file) as image:
        return send(client, jpeg(image, 2400), jpeg(image, 640))
