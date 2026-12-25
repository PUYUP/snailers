"""Home REST API v1: /api/v1/home/"""

from django.urls import path

from apps.home.api.v1 import views

app_name = "home"

urlpatterns = [path("home/", views.HomeView.as_view(), name="home")]
