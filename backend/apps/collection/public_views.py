"""Read-only views of shared items, for anyone with the link (no account needed)."""

from typing import Any

from django.http import HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404, render
from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.collection.sharing import share_url, shared_lot, visible_materials
from apps.core.media import signed_url


class PublicPhotoSerializer(serializers.Serializer[Any]):
    image = serializers.URLField()
    thumbnail = serializers.URLField()
    caption = serializers.CharField()


class PublicPurchaseSerializer(serializers.Serializer[Any]):
    """Only what the owner shares; the other fields are null."""

    units = serializers.IntegerField()
    acquired_on = serializers.DateField(allow_null=True)
    unit_price = serializers.DecimalField(max_digits=12, decimal_places=2, allow_null=True)
    currency = serializers.CharField(allow_null=True)
    place = serializers.CharField(allow_null=True)
    place_url = serializers.CharField(allow_null=True)
    reason = serializers.CharField(allow_null=True)


class PublicMaterialSerializer(serializers.Serializer[Any]):
    name = serializers.CharField()
    kind = serializers.ChoiceField(Item.Kind.choices)
    part_name = serializers.CharField(allow_null=True)
    quantity = serializers.IntegerField(allow_null=True)
    share_url = serializers.URLField(allow_null=True, help_text="The material's own page.")


class PublicItemSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    kind = serializers.ChoiceField(Item.Kind.choices)
    name = serializers.CharField()
    description = serializers.CharField()
    unit = serializers.CharField()
    tags = serializers.ListField(child=serializers.CharField())
    owner_name = serializers.CharField()
    photos = PublicPhotoSerializer(many=True)
    purchases = PublicPurchaseSerializer(many=True)
    materials = PublicMaterialSerializer(many=True)
    hidden_materials = serializers.IntegerField(help_text="Private materials, not listed.")
    created_at = serializers.DateTimeField()


def public_item(item: Item, request: HttpRequest) -> dict[str, Any]:
    materials, hidden = visible_materials(item) if item.kind == Item.Kind.CREATION else ([], 0)
    return {
        "id": item.id,
        "kind": item.kind,
        "name": item.name,
        "description": item.description,
        "unit": item.unit,
        "tags": sorted(tag.name for tag in item.tags.all()),
        "owner_name": item.owner.name or "A collector",
        "photos": [
            {
                "image": signed_url(photo.image, request),
                "thumbnail": signed_url(photo.thumbnail or photo.image, request),
                "caption": photo.caption,
            }
            for photo in item.photos.all()
        ],
        "purchases": [shared_lot(lot, item.shared_acquisition_fields) for lot in item.lots.all()]
        if item.shared_acquisition_fields
        else [],
        "materials": [
            {
                "name": usage.material.name,
                "kind": usage.material.kind,
                "part_name": usage.part.name if usage.part else None,
                "quantity": usage.quantity,
                "share_url": share_url(usage.material, request),
            }
            for usage in materials
        ],
        "hidden_materials": hidden,
        "created_at": item.created_at,
    }


def _shared_item(pk: Any) -> Item:
    items = Item.objects.select_related("owner").prefetch_related(  # type: ignore[misc]
        "photos", "lots", "tags"
    )  # django-stubs doesn't know taggit's manager; taggit supports prefetching it.
    return get_object_or_404(
        items,
        pk=pk,
        archived_at__isnull=True,
        visibility__in=[Item.Visibility.UNLISTED, Item.Visibility.PUBLIC],
    )


@extend_schema(tags=["public"])
class PublicItemView(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        summary="A shared item, as anyone with its link sees it",
        responses=PublicItemSerializer,
        auth=[],
    )
    def get(self, request: Request, pk: str) -> Response:
        item = _shared_item(pk)
        return Response(PublicItemSerializer(public_item(item, request)).data)


def public_item_page(request: HttpRequest, pk: Any) -> HttpResponse:
    """The page behind a share link."""
    item = _shared_item(pk)
    response = render(request, "collection/public_item.html", {"item": public_item(item, request)})
    response["Cache-Control"] = "private, max-age=300"  # photo URLs inside expire
    response["X-Robots-Tag"] = "noindex" if item.visibility == Item.Visibility.UNLISTED else "all"
    return response
