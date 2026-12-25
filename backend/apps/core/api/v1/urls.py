"""REST API v1 of what every app needs: /api/v1/uploads/"""

from django.urls import path

from apps.core.api.v1 import views

app_name = "core"

urlpatterns = [path("uploads/", views.UploadView.as_view(), name="uploads")]
