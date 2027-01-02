"""
Collection API. Everything is scoped to the signed-in owner; other users' objects are
404, never 403, so ids don't reveal what exists. Writes go through
`apps.collection.services`.
"""

import datetime as dt
from typing import Any, cast

import django_filters
from django.contrib.contenttypes.models import ContentType
from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, QuerySet
from django.shortcuts import get_object_or_404
from django.utils.translation import gettext as _
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.collection import copies, queries, services
from apps.collection.api.v1.serializers import (
    AdjustmentSerializer,
    CopySerializer,
    DrawerSerializer,
    ItemCountSerializer,
    ItemCreateSerializer,
    ItemDetailSerializer,
    ItemEventSerializer,
    ItemPartSerializer,
    ItemRefSerializer,
    ItemSerializer,
    ItemUpdateSerializer,
    LotCreateSerializer,
    LotSerializer,
    LotUpdateSerializer,
    MonthOfUseSerializer,
    PartCreateSerializer,
    PartUpdateSerializer,
    PhotoCreateSerializer,
    PhotoSerializer,
    PhotoUpdateSerializer,
    TagSerializer,
    UsageCreateSerializer,
    UsageReverseSerializer,
    UsageSerializer,
    UtcOffsetSerializer,
)
from apps.collection.models import (
    Item,
    ItemEvent,
    ItemPart,
    ItemPhoto,
    Lot,
    Usage,
)
from apps.core.api.pagination import CursorPagination
from apps.core.models import UUIDTaggedItem
from apps.modules.filters import MODULE_PARAMETER, by_module
from apps.people import services as people
from apps.users.models import User


class HistoryPagination(CursorPagination):
    ordering = "-recorded_at"


class UsagePagination(CursorPagination):
    ordering = "-occurred_at"


def _me(request: Request) -> User:
    """The signed-in user (every view here requires authentication)."""
    return cast(User, request.user)


def _validated(serializer_class: type, request: Request, **kwargs: Any) -> dict[str, Any]:
    serializer = serializer_class(data=request.data, **kwargs)
    serializer.is_valid(raise_exception=True)
    return dict(serializer.validated_data)


def _usages(request: Request) -> QuerySet[Usage]:
    return (
        Usage.objects.filter(creation__owner=_me(request))
        .select_related("creation", "material", "part", "reversal")
        .prefetch_related(
            "movements",
            queries.first_photos("creation__photos"),
            queries.first_photos("material__photos"),
        )
    )


class ItemFilter(django_filters.FilterSet):
    q = django_filters.CharFilter(method="search", label="Search name and description")
    tag = django_filters.CharFilter(method="by_tag", label="Hashtag, with or without '#'")
    archived = django_filters.BooleanFilter(
        method="by_archived", label="Archived items (default: only unarchived)"
    )
    retired = django_filters.BooleanFilter(
        method="by_retired", label="Used up, broken or lost (true) / anything else (false)"
    )
    inventory = django_filters.BooleanFilter(
        method="by_inventory", label="Materials and tools (true) / creations (false)"
    )
    draft = django_filters.BooleanFilter(
        method="by_draft", label="Creations still in the making (true) / finished (false)"
    )

    wishlist = django_filters.BooleanFilter(
        method="by_wishlist", label="On the wishlist: wanted, or to buy again"
    )
    low = django_filters.BooleanFilter(method="by_low", label="Materials that run out soon")
    usable = django_filters.BooleanFilter(
        method="by_usable",
        label="Can go into a creation now: a material with some left, or a tool in use",
    )

    class Meta:
        model = Item
        fields = ("module", "kind", "status", "visibility")

    def search(self, queryset: QuerySet[Item], name: str, value: str) -> QuerySet[Item]:
        return queryset.filter(Q(name__icontains=value) | Q(description__icontains=value))

    def by_tag(self, queryset: QuerySet[Item], name: str, value: str) -> QuerySet[Item]:
        return queryset.filter(tags__name=services.normalize_tag(value))

    def by_archived(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        return queryset.filter(archived_at__isnull=not value)

    def by_inventory(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        creation = Q(kind=Item.Kind.CREATION)
        return queryset.filter(~creation if value else creation)

    def by_draft(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        return queryset.filter(kind=Item.Kind.CREATION, published_at__isnull=value)

    def by_retired(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        retired = Q(status__in=Item.RETIRED)
        return queryset.filter(retired if value else ~retired)

    def by_wishlist(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        listed = Q(status=Item.Status.WANTED) | Q(buy_again=True)
        return queryset.filter(listed if value else ~listed)

    def by_low(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        low = Q(pk__in=queries.running_low(_me(self.request)))
        return queryset.filter(low if value else ~low)

    def by_usable(self, queryset: QuerySet[Item], name: str, value: bool) -> QuerySet[Item]:
        left = Exists(ItemPart.objects.filter(item=OuterRef("pk"), quantity__gt=0))
        usable = Q(status=Item.Status.ACTIVE) & (
            Q(kind=Item.Kind.DURABLE) | (Q(kind=Item.Kind.CONSUMABLE) & left)
        )
        return queryset.filter(usable if value else ~usable)

    @property
    def qs(self) -> QuerySet[Item]:
        queryset = super().qs
        if self.form.cleaned_data.get("archived") is None:
            queryset = queryset.filter(archived_at__isnull=True)
        return queryset


@extend_schema(tags=["collection"])
@extend_schema_view(
    list=extend_schema(summary="List my items"),
    retrieve=extend_schema(summary="Item detail with parts, purchases and photos"),
    create=extend_schema(
        summary="Add an item",
        request=ItemCreateSerializer,
        responses={201: ItemDetailSerializer},
    ),
    partial_update=extend_schema(
        summary="Change an item (logged in its history)",
        request=ItemUpdateSerializer,
        responses=ItemDetailSerializer,
    ),
)
class ItemViewSet(
    mixins.ListModelMixin,
    mixins.RetrieveModelMixin,
    mixins.CreateModelMixin,
    mixins.UpdateModelMixin,
    viewsets.GenericViewSet[Item],
):
    queryset = Item.objects.none()  # for schema generation; see get_queryset
    serializer_class = ItemDetailSerializer
    filterset_class = ItemFilter
    filter_backends = [django_filters.rest_framework.DjangoFilterBackend]
    http_method_names = ["get", "post", "patch", "head", "options"]

    def get_queryset(self) -> QuerySet[Item]:
        mine = Item.objects.filter(owner=_me(self.request))
        if self.action == "retrieve":
            return self._with_all_of_it(mine)
        mine = mine.exclude(kind=Item.Kind.PAGE)  # the digital journal has its own place
        if self.action == "list":
            return self._for_cards(mine, queries.first_photos())
        # Something is done with one of them, or only a part of it is asked for: what was made
        # live has hundreds of photos, and nobody looks at them here.
        return mine

    def _for_cards(self, items: QuerySet[Item], photos: Any) -> QuerySet[Item]:
        # django-stubs doesn't know taggit's manager; taggit supports prefetching it.
        return (
            items.select_related("live_session")
            .prefetch_related("tags", "parts", photos)  # type: ignore[misc]
            .annotate(times_used=queries.times_used())
        )

    def _with_all_of_it(self, items: QuerySet[Item]) -> QuerySet[Item]:
        return self._for_cards(items, "photos").prefetch_related("lots")

    def filter_queryset(self, queryset: Any) -> Any:
        # Filters are for lists. One that's asked for by its id is there, archived or not.
        return queryset if self.detail else super().filter_queryset(queryset)

    def get_serializer_class(self) -> type:
        if self.action == "list":
            return ItemSerializer
        if self.action in ("retrieve", "create", "partial_update"):
            return ItemDetailSerializer
        return super().get_serializer_class()  # an action's own serializer_class

    @extend_schema(
        summary="How many of my items match", filters=True, responses=ItemCountSerializer
    )
    @action(detail=False, methods=["get"], pagination_class=None)
    def count(self, request: Request) -> Response:
        return Response({"count": self.filter_queryset(self.get_queryset()).count()})

    @extend_schema(
        summary="Choose what's in my drawer, for everyone to see",
        filters=False,
        request=DrawerSerializer,
        responses={204: None},
    )
    @action(detail=False, methods=["post"], pagination_class=None)
    def drawer(self, request: Request) -> Response:
        services.arrange_drawer(_me(request), **_validated(DrawerSerializer, request))
        return Response(status=status.HTTP_204_NO_CONTENT)

    def _detail(self, item: Item, status_code: int = status.HTTP_200_OK) -> Response:
        item = self._with_all_of_it(Item.objects.filter(owner=_me(self.request))).get(pk=item.pk)
        return Response(
            ItemDetailSerializer(item, context={"request": self.request}).data, status_code
        )

    def create(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        data = _validated(ItemCreateSerializer, request)
        data["materials"] = self._materials(data.get("materials", []))
        guests = data.pop("guests", [])
        with transaction.atomic():
            item = services.create_item(_me(request), **data)
            if guests:
                people.choose(item, add=guests)
        return self._detail(item, status.HTTP_201_CREATED)

    def _materials(self, entries: list[dict[str, Any]]) -> list[dict[str, Any]]:
        """Material/part ids -> the owner's objects (400, not 404: it's one field of many)."""
        mine = Item.objects.filter(owner=_me(self.request))
        materials = mine.in_bulk({entry["material"] for entry in entries})
        parts = ItemPart.objects.filter(item__in=materials).in_bulk(
            {entry["part"] for entry in entries if entry.get("part")}
        )
        found = []
        for entry in entries:
            material = materials.get(entry["material"])
            if material is None:
                raise ValidationError({"materials": [_("One of the materials doesn't exist.")]})
            part = parts.get(entry["part"]) if entry.get("part") else None
            if entry.get("part") and (part is None or part.item_id != material.pk):
                raise ValidationError(
                    {
                        "materials": [
                            _("%(material)s: that design doesn't exist.") % {"material": material}
                        ]
                    }
                )
            found.append({**entry, "material": material, "part": part})
        return found

    def partial_update(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        data = _validated(ItemUpdateSerializer, request)
        with transaction.atomic():
            item = services.update_item(self.get_object(), _me(request), **data)
            if data.get("visibility") == Item.Visibility.SELECTED:
                people.tell_chosen(item)
        return self._detail(item)

    @extend_schema(summary="Purchases of an item", responses=LotSerializer(many=True))
    @action(detail=True, methods=["get"], pagination_class=None, filter_backends=[])
    def lots(self, request: Request, pk: str) -> Response:
        return Response(LotSerializer(self.get_object().lots.all(), many=True).data)

    @extend_schema(
        summary="Record a purchase (adds its units to stock)",
        request=LotCreateSerializer,
        responses={201: LotSerializer},
    )
    @lots.mapping.post
    def add_lot(self, request: Request, pk: str) -> Response:
        data = _validated(LotCreateSerializer, request)
        lot = services.add_lot(self.get_object(), _me(request), **data)
        return Response(LotSerializer(lot).data, status.HTTP_201_CREATED)

    @extend_schema(
        summary="Correct stock or record lost units",
        request=AdjustmentSerializer,
        responses=ItemPartSerializer,
    )
    @action(detail=True, methods=["post"])
    def adjustments(self, request: Request, pk: str) -> Response:
        item = self.get_object()
        data = _validated(AdjustmentSerializer, request)
        part_id = data.pop("part", None)
        parts = list(item.parts.all())
        if part_id is None and len(parts) == 1:
            part = parts[0]
        else:
            part = get_object_or_404(ItemPart, pk=part_id, item=item)
        services.adjust_stock(part, _me(request), **data)
        part.refresh_from_db()
        return Response(ItemPartSerializer(part).data)

    @extend_schema(
        summary="Add a design (purchases already made get its units too)",
        request=PartCreateSerializer,
        responses={201: ItemPartSerializer},
    )
    @action(detail=True, methods=["post"])
    def parts(self, request: Request, pk: str) -> Response:
        data = _validated(PartCreateSerializer, request)
        part = services.add_part(self.get_object(), _me(request), **data)
        return Response(ItemPartSerializer(part).data, status.HTTP_201_CREATED)

    @extend_schema(
        summary="Add a photo",
        request=PhotoCreateSerializer,
        responses={201: PhotoSerializer},
    )
    @action(detail=True, methods=["post"])
    def photos(self, request: Request, pk: str) -> Response:
        data = _validated(PhotoCreateSerializer, request)
        photo = services.add_photo(self.get_object(), _me(request), **data)
        return Response(
            PhotoSerializer(photo, context={"request": request}).data, status.HTTP_201_CREATED
        )

    @extend_schema(
        summary="Everything that happened to an item, newest first",
        responses=ItemEventSerializer(many=True),
    )
    @action(
        detail=True,
        methods=["get"],
        pagination_class=HistoryPagination,
        filter_backends=[],
        serializer_class=ItemEventSerializer,
    )
    def history(self, request: Request, pk: str) -> Response:
        events: QuerySet[Any] = ItemEvent.objects.filter(item=self.get_object())
        page: list[Any] = self.paginate_queryset(events) or []
        context = self.get_serializer_context()
        others = Item.objects.filter(
            owner=_me(request), id__in={e.other_item_id for e in page if e.other_item_id}
        ).prefetch_related(queries.first_photos())
        refs = ItemRefSerializer(others, many=True, context=context).data
        covers = {ref["id"]: ref["thumbnail"] for ref in refs}
        return self.get_paginated_response(
            ItemEventSerializer(page, many=True, context={**context, "covers": covers}).data
        )

    @extend_schema(summary="Where this item was used", responses=UsageSerializer(many=True))
    @action(
        detail=True,
        methods=["get"],
        url_path="used-in",
        pagination_class=UsagePagination,
        filter_backends=[],
        serializer_class=UsageSerializer,
    )
    def used_in(self, request: Request, pk: str) -> Response:
        return self._paginated(_usages(request).filter(material=self.get_object()), UsageSerializer)

    @extend_schema(
        summary="How often this item was used, month by month",
        description="From its first use to now, at least 6 and at most 24 months. "
        "Empty if it was never used.",
        parameters=[UtcOffsetSerializer],
        responses=MonthOfUseSerializer(many=True),
    )
    @action(detail=True, methods=["get"], url_path="use", pagination_class=None, filter_backends=[])
    def use_by_month(self, request: Request, pk: str) -> Response:
        query = UtcOffsetSerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        zone = dt.timezone(dt.timedelta(minutes=query.validated_data["utc_offset"]))
        months = queries.use_by_month(self.get_object(), zone)
        return Response(MonthOfUseSerializer(months, many=True).data)

    @extend_schema(summary="What this creation is made of", responses=UsageSerializer(many=True))
    @action(
        detail=True,
        methods=["get"],
        pagination_class=UsagePagination,
        filter_backends=[],
        serializer_class=UsageSerializer,
    )
    def materials(self, request: Request, pk: str) -> Response:
        return self._paginated(_usages(request).filter(creation=self.get_object()), UsageSerializer)

    def _paginated(self, queryset: QuerySet[Any], serializer_class: type) -> Response:
        page = self.paginate_queryset(queryset)
        return self.get_paginated_response(
            serializer_class(page, many=True, context=self.get_serializer_context()).data
        )


@extend_schema(tags=["collection"])
@extend_schema_view(
    partial_update=extend_schema(
        summary="Change purchase details (not units)",
        request=LotUpdateSerializer,
        responses=LotSerializer,
    ),
)
class LotViewSet(mixins.UpdateModelMixin, viewsets.GenericViewSet[Lot]):
    queryset = Lot.objects.none()  # for schema generation; see get_queryset
    serializer_class = LotSerializer
    http_method_names = ["patch", "options"]

    def get_queryset(self) -> QuerySet[Lot]:
        return Lot.objects.filter(item__owner=_me(self.request)).select_related("item")

    def partial_update(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        data = _validated(LotUpdateSerializer, request)
        lot = services.update_lot(self.get_object(), _me(request), **data)
        return Response(LotSerializer(lot).data)


@extend_schema(tags=["collection"])
@extend_schema_view(
    partial_update=extend_schema(
        summary="Rename a design",
        request=PartUpdateSerializer,
        responses=ItemPartSerializer,
    ),
)
class PartViewSet(mixins.UpdateModelMixin, viewsets.GenericViewSet[ItemPart]):
    queryset = ItemPart.objects.none()  # for schema generation; see get_queryset
    serializer_class = ItemPartSerializer
    http_method_names = ["patch", "options"]

    def get_queryset(self) -> QuerySet[ItemPart]:
        return ItemPart.objects.filter(item__owner=_me(self.request)).select_related("item")

    def partial_update(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        data = _validated(PartUpdateSerializer, request)
        part = services.rename_part(self.get_object(), _me(request), **data)
        return Response(ItemPartSerializer(part).data)


@extend_schema(tags=["collection"])
@extend_schema_view(
    partial_update=extend_schema(
        summary="Change a photo's caption or position (0 = cover)",
        request=PhotoUpdateSerializer,
        responses=PhotoSerializer,
    ),
    destroy=extend_schema(summary="Remove a photo (logged in the item's history)"),
)
class PhotoViewSet(
    mixins.UpdateModelMixin, mixins.DestroyModelMixin, viewsets.GenericViewSet[ItemPhoto]
):
    queryset = ItemPhoto.objects.none()  # for schema generation; see get_queryset
    serializer_class = PhotoSerializer
    http_method_names = ["get", "patch", "delete", "options"]
    pagination_class = None
    AT_ONCE = 50

    def get_queryset(self) -> QuerySet[ItemPhoto]:
        return ItemPhoto.objects.filter(item__owner=_me(self.request)).select_related("item")

    @extend_schema(
        summary="Some of my photos, for their addresses: those expire within hours",
        parameters=[
            OpenApiParameter(
                "ids", str, required=True, description="Up to 50, with commas in between."
            )
        ],
        responses=PhotoSerializer(many=True),
    )
    def list(self, request: Request) -> Response:
        asked = [one for one in request.query_params.get("ids", "").split(",") if one]
        ids = [serializers.UUIDField().run_validation(one) for one in asked[: self.AT_ONCE]]
        photos = self.get_queryset().filter(pk__in=ids)
        return Response(PhotoSerializer(photos, many=True, context={"request": request}).data)

    def partial_update(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        data = _validated(PhotoUpdateSerializer, request)
        photo = services.update_photo(self.get_object(), _me(request), **data)
        return Response(PhotoSerializer(photo, context={"request": request}).data)

    def perform_destroy(self, instance: ItemPhoto) -> None:
        services.remove_photo(instance, _me(self.request))


@extend_schema(tags=["collection"])
@extend_schema_view(
    retrieve=extend_schema(summary="A usage, with the purchases its units came from"),
    create=extend_schema(
        summary="Use a material in a creation (takes stock, oldest purchase first)",
        request=UsageCreateSerializer,
        responses={201: UsageSerializer},
    ),
)
class UsageViewSet(
    mixins.RetrieveModelMixin, mixins.CreateModelMixin, viewsets.GenericViewSet[Usage]
):
    queryset = Usage.objects.none()  # for schema generation; see get_queryset
    serializer_class = UsageSerializer
    http_method_names = ["get", "post", "options"]

    def get_queryset(self) -> QuerySet[Usage]:
        return _usages(self.request)

    def _owned(self, model: type, pk: Any) -> Any:
        return get_object_or_404(model, pk=pk, owner=_me(self.request))

    def create(self, request: Request, *args: Any, **kwargs: Any) -> Response:
        data = _validated(UsageCreateSerializer, request)
        creation = self._owned(Item, data.pop("creation"))
        material = self._owned(Item, data.pop("material"))
        part_id = data.pop("part", None)
        part = get_object_or_404(ItemPart, pk=part_id, item=material) if part_id else None
        usage = services.use_material(
            _me(request),
            creation=creation,
            material=material,
            part=part,
            **data,
        )
        return Response(
            UsageSerializer(
                self.get_queryset().get(pk=usage.pk), context=self.get_serializer_context()
            ).data,
            status.HTTP_201_CREATED,
        )

    @extend_schema(
        summary="Undo a usage (stock goes back to the same purchases)",
        request=UsageReverseSerializer,
        responses=UsageSerializer,
    )
    @action(detail=True, methods=["post"])
    def reverse(self, request: Request, pk: str) -> Response:
        data = _validated(UsageReverseSerializer, request)
        services.reverse_usage(self.get_object(), _me(request), **data)
        return Response(self.get_serializer(self.get_queryset().get(pk=pk)).data)


@extend_schema(tags=["collection"])
class TagViewSet(viewsets.ViewSet):
    @extend_schema(
        summary="My hashtags, with how many (unarchived) items use each",
        parameters=[MODULE_PARAMETER],
        responses=TagSerializer(many=True),
    )
    def list(self, request: Request) -> Response:
        mine = by_module(Item.objects.filter(owner=_me(request), archived_at__isnull=True), request)
        rows = (
            UUIDTaggedItem.objects.filter(
                content_type=ContentType.objects.get_for_model(Item),
                object_id__in=mine.values("id"),
            )
            .values("tag__name")
            .annotate(item_count=Count("id"))
            .order_by("tag__name")
        )
        tags = [{"name": row["tag__name"], "item_count": row["item_count"]} for row in rows]
        return Response(TagSerializer(tags, many=True).data)


class CopyView(APIView):
    @extend_schema(
        tags=["collection"],
        summary="My collection to keep on the phone, part by part, and then what changed",
        parameters=[
            OpenApiParameter("after", str, description="`next` of the part before; none at first.")
        ],
        responses=CopySerializer,
    )
    def get(self, request: Request) -> Response:
        part = copies.part(_me(request), request.query_params.get("after", ""))
        # What runs out soon is worked out on the phone, on the day it's looked at.
        context: dict[str, Any] = {"request": request, "running_low": {}}
        return Response(CopySerializer(part, context=context).data)
