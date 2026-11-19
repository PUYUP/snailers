from rest_framework.routers import SimpleRouter

from apps.collection import views

app_name = "collection"

router = SimpleRouter()
router.register("items", views.ItemViewSet, basename="item")
router.register("lots", views.LotViewSet, basename="lot")
router.register("parts", views.PartViewSet, basename="part")
router.register("photos", views.PhotoViewSet, basename="photo")
router.register("usages", views.UsageViewSet, basename="usage")
router.register("tags", views.TagViewSet, basename="tag")

urlpatterns = router.urls
