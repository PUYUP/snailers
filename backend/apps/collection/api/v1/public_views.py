"""REST API v1 for shared items, for anyone with the link (no account needed)."""

from typing import Any

from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.collection.models import Item
from apps.collection.sharing import public_item, shared_item_or_404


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
    sensitive = serializers.BooleanField(
        help_text="Show blurred until the viewer chooses to see it."
    )
    created_at = serializers.DateTimeField()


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
        item = shared_item_or_404(pk)
        return Response(PublicItemSerializer(public_item(item, request)).data)
