"""Journal REST API v1: /api/v1/journal/..."""

from django.urls import path

from apps.journal.api.v1 import views

app_name = "journal"

urlpatterns = [
    path("journal/changes/", views.ChangesView.as_view(), name="changes"),
    path("journal/pages/", views.PagesView.as_view(), name="pages"),
    path("journal/pages/<str:key>/", views.PageView.as_view(), name="page"),
    path("journal/shown/<uuid:pk>/", views.ShownView.as_view(), name="shown"),
    path(
        "journal/shown/<uuid:pk>/recordings/<int:at>/",
        views.ShownRecordingView.as_view(),
        name="shown-recording",
    ),
    path("journal/times/", views.TimesView.as_view(), name="times"),
    path("journal/recordings/<str:page>/", views.RecordingView.as_view(), name="recording"),
    path(
        "journal/recordings/<str:page>/<str:key>/",
        views.RecordingPieceView.as_view(),
        name="recording-piece",
    ),
    path("journal/made/", views.MadeView.as_view(), name="made"),
    path("journal/made/shown/", views.ShownMadeView.as_view(), name="shown-made"),
    path("journal/made/taken/", views.TakenView.as_view(), name="taken"),
    path("journal/made/<uuid:pk>/", views.MadeThingView.as_view(), name="made-thing"),
    path("journal/made/<uuid:pk>/take/", views.TakeMadeView.as_view(), name="take-made"),
    path("journal/made/<uuid:pk>/report/", views.ReportMadeView.as_view(), name="report-made"),
    path("journal/pictures/", views.PicturesView.as_view(), name="pictures"),
    path("journal/pictures/kept/", views.PicturesKeptView.as_view(), name="pictures-kept"),
]
