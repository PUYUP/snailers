"""Feed REST API v1: /api/v1/feed/..."""

from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.feed.api.v1 import views

app_name = "feed"

router = SimpleRouter()
router.register("authors", views.AuthorViewSet, basename="author")
router.register("drawer", views.DrawerViewSet, basename="drawer")
router.register("reports", views.SentReportViewSet, basename="report")
router.register("tags", views.TagViewSet, basename="tag")
router.register("", views.FeedViewSet, basename="item")

urlpatterns = [
    path("feed/challenge/", views.ChallengeView.as_view(), name="challenge"),
    path("feed/", include(router.urls)),
]
