"""Journal REST API v1: /api/v1/journal/..."""

from django.urls import path

from apps.journal.api.v1 import views

app_name = "journal"

urlpatterns = [
    path("journal/changes/", views.ChangesView.as_view(), name="changes"),
    path("journal/pages/<str:key>/", views.PageView.as_view(), name="page"),
    path("journal/shown/<uuid:pk>/", views.ShownView.as_view(), name="shown"),
    path(
        "journal/shown/<uuid:pk>/recordings/<int:at>/",
        views.ShownRecordingView.as_view(),
        name="shown-recording",
    ),
    path("journal/recordings/<str:page>/", views.RecordingView.as_view(), name="recording"),
    path(
        "journal/recordings/<str:page>/<str:key>/",
        views.RecordingPieceView.as_view(),
        name="recording-piece",
    ),
    path("journal/pictures/", views.PicturesView.as_view(), name="pictures"),
    path("journal/pictures/kept/", views.PicturesKeptView.as_view(), name="pictures-kept"),
]
