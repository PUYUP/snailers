"""Notifications REST API v1: /api/v1/notifications/..."""

from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.notifications.api.v1 import views

app_name = "notifications"

router = SimpleRouter()
router.register("", views.NotificationViewSet, basename="notification")

urlpatterns = [path("notifications/", include(router.urls))]
