"""Users REST API v1: /api/v1/users/..."""

from django.urls import path

from apps.users.api.v1 import views

app_name = "users"

urlpatterns = [
    path("users/me/", views.MeView.as_view(), name="me"),
    path("users/me/delete/", views.DeleteAccountView.as_view(), name="delete-account"),
    path("users/me/profile/", views.ProfileView.as_view(), name="profile"),
    path("users/me/profile/avatar/", views.AvatarView.as_view(), name="avatar"),
]
