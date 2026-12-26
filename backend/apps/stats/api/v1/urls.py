"""Stats REST API v1: /api/v1/stats/"""

from django.urls import path

from apps.stats.api.v1 import views

app_name = "stats"

urlpatterns = [
    path("stats/", views.StatsView.as_view(), name="stats"),
    path("stats/book/", views.BookView.as_view(), name="book"),
]
