"""snailog PRO REST API v1: /api/v1/pro/"""

from django.urls import path

from apps.pro.api.v1 import views

app_name = "pro"

urlpatterns = [
    path("pro/", views.ProView.as_view(), name="pro"),
    path("pro/refresh/", views.RefreshView.as_view(), name="refresh"),
    path("pro/events/", views.EventsView.as_view(), name="events"),
]
