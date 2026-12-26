"""Live REST API v1: /api/v1/live/..."""

from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.live.api.v1 import views

app_name = "live"

router = SimpleRouter()
router.register("planned", views.PlannedLiveViewSet, basename="planned")
router.register("", views.LiveViewSet, basename="session")

urlpatterns = [path("live/", include(router.urls))]
