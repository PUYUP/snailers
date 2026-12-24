"""Activity REST API v1: /api/v1/activity/"""

from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.activity.api.v1 import views

app_name = "activity"

router = SimpleRouter()
router.register("", views.ActivityViewSet, basename="activity")

urlpatterns = [path("activity/", include(router.urls))]
