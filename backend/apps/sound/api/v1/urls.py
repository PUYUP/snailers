"""Sound REST API v1: /api/v1/sound/..."""

from django.urls import path

from apps.sound.api.v1 import views

app_name = "sound"

urlpatterns = [
    path("sound/room/", views.RoomView.as_view(), name="room"),
    path("sound/handovers/", views.HandoversView.as_view(), name="handovers"),
    path("sound/handovers/kept/", views.HandoverKeptView.as_view(), name="handover-kept"),
    path("sound/handovers/<uuid:pk>/", views.HandoverView.as_view(), name="handover"),
]
