from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.modules.api.v1 import views

app_name = "modules"

router = SimpleRouter()
router.register("", views.ModuleViewSet, basename="module")

urlpatterns = [path("modules/", include(router.urls))]
