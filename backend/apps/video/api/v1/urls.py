"""Video REST API v1: /api/v1/video/..."""

from django.urls import path

from apps.video.api.v1 import views

app_name = "video"

urlpatterns = [
    path("video/cloud/", views.VideoCloudView.as_view(), name="cloud"),
    path("video/cloud/claim/", views.VideoCloudClaimView.as_view(), name="cloud-claim"),
    path("video/cloud/<uuid:take>/", views.VideoCloudTakeView.as_view(), name="cloud-take"),
]
