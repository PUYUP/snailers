"""Re-encode uploaded photos: upright, square (1:1), size-capped, no metadata, plus a
thumbnail."""

import io
from dataclasses import dataclass

from django.core.files.base import ContentFile
from PIL import Image, ImageOps

FULL_SIZE = 2400
THUMBNAIL_SIZE = 640
MAX_UPLOAD_BYTES = 20 * 1024 * 1024


@dataclass(frozen=True)
class ProcessedPhoto:
    full: ContentFile[bytes]
    thumbnail: ContentFile[bytes]


def process_photo(upload: io.IOBase | object) -> ProcessedPhoto:
    """Rotate per EXIF, then drop all metadata (phone photos carry GPS location), crop
    to a centered square (every photo in the app is 1:1), cap the size, and encode a
    full-size JPEG and a thumbnail."""
    with Image.open(upload) as source:  # type: ignore[arg-type]
        image = ImageOps.exif_transpose(source)
        image = _flatten(image)
        return ProcessedPhoto(
            full=_jpeg(_fit(image, FULL_SIZE), quality=88),
            thumbnail=_jpeg(_fit(image, THUMBNAIL_SIZE), quality=80),
        )


def _flatten(image: Image.Image) -> Image.Image:
    """Transparent images (stickers!) go onto white paper, not black."""
    if image.mode in ("RGBA", "LA") or (image.mode == "P" and "transparency" in image.info):
        rgba = image.convert("RGBA")
        paper = Image.new("RGB", rgba.size, "white")
        paper.paste(rgba, mask=rgba.getchannel("A"))
        return paper
    return image.convert("RGB")


def _fit(image: Image.Image, size: int) -> Image.Image:
    """Centered square, at most `size` px (never upscaled)."""
    side = min(*image.size, size)
    return ImageOps.fit(image, (side, side), Image.Resampling.LANCZOS)


def _jpeg(image: Image.Image, *, quality: int) -> ContentFile[bytes]:
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", quality=quality, optimize=True, progressive=True)
    return ContentFile(buffer.getvalue())
