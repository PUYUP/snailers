"""Export REST API v1: /api/v1/export/"""

from django.urls import path

from apps.export.api.v1 import views

app_name = "export"

urlpatterns = [path("export/", views.ExportView.as_view(), name="export")]
