from django.urls import path

from apps.collection.public_views import PublicItemView

app_name = "public"

urlpatterns = [
    path("items/<uuid:pk>/", PublicItemView.as_view(), name="item"),
]
