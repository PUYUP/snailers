"""Re-encode uploaded photos: upright, in their own shape, size-capped, no metadata, plus
a thumbnail."""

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
    aspect_ratio: float  # width / height


def process_photo(upload: io.IOBase | object, *, square: bool = False) -> ProcessedPhoto:
    """Rotate per EXIF, then drop all metadata (phone photos carry GPS location), cap the
    size, and encode a full-size JPEG and a thumbnail. Photos keep their proportions;
    `square` crops to the centre instead (avatars)."""
    with Image.open(upload) as source:  # type: ignore[arg-type]
        image = ImageOps.exif_transpose(source)
        image = _flatten(image)
        if square:
            side = min(image.size)
            image = ImageOps.fit(image, (side, side), Image.Resampling.LANCZOS)
        return ProcessedPhoto(
            full=_jpeg(_fit(image, FULL_SIZE), quality=88),
            thumbnail=_jpeg(_fit(image, THUMBNAIL_SIZE), quality=80),
            aspect_ratio=image.width / image.height,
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
    """A copy with its longest side at most `size` px (never upscaled)."""
    copy = image.copy()
    copy.thumbnail((size, size), Image.Resampling.LANCZOS)
    return copy


def _jpeg(image: Image.Image, *, quality: int) -> ContentFile[bytes]:
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", quality=quality, optimize=True, progressive=True)
    return ContentFile(buffer.getvalue())
