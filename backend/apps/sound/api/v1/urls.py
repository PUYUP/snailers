"""Sound REST API v1: /api/v1/sound/..."""

from django.urls import path

from apps.sound.api.v1 import views

app_name = "sound"

urlpatterns = [
    path("sound/room/", views.RoomView.as_view(), name="room"),
    path("sound/handovers/", views.HandoversView.as_view(), name="handovers"),
    path("sound/handovers/kept/", views.HandoverKeptView.as_view(), name="handover-kept"),
    path("sound/handovers/<uuid:pk>/", views.HandoverView.as_view(), name="handover"),
    path("sound/shares/", views.SharesView.as_view(), name="shares"),
    path("sound/shares/kept/", views.ShareKeptView.as_view(), name="share-kept"),
    path("sound/shares/full/", views.ShareFullView.as_view(), name="share-full"),
    path("sound/shares/<str:kind>/<str:about>/", views.ShareView.as_view(), name="share"),
    path("sound/cloud/", views.CloudView.as_view(), name="cloud"),
    path("sound/cloud/claim/", views.CloudClaimView.as_view(), name="cloud-claim"),
    path(
        "sound/cloud/<str:kind>/<str:about>/",
        views.CloudRecordingView.as_view(),
        name="cloud-recording",
    ),
    path("sound/heard/<uuid:creation>/", views.HeardView.as_view(), name="heard"),
]
