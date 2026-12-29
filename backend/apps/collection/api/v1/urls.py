"""Collection REST API v1: /api/v1/collection/... (owner) and /api/v1/public/... (anyone)."""

from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.collection.api.v1 import public_views, views

app_name = "collection"

router = SimpleRouter()
router.register("items", views.ItemViewSet, basename="item")
router.register("lots", views.LotViewSet, basename="lot")
router.register("parts", views.PartViewSet, basename="part")
router.register("photos", views.PhotoViewSet, basename="photo")
router.register("usages", views.UsageViewSet, basename="usage")
router.register("tags", views.TagViewSet, basename="tag")

urlpatterns = [
    path("collection/", include(router.urls)),
    path("collection/copy/", views.CopyView.as_view(), name="copy"),
    path("public/items/<uuid:pk>/", public_views.PublicItemView.as_view(), name="public-item"),
]
