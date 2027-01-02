"""People REST API v1: /api/v1/people/..."""

from django.urls import include, path
from rest_framework.routers import SimpleRouter

from apps.people.api.v1 import views

app_name = "people"

router = SimpleRouter()
router.register("circles", views.CircleViewSet, basename="circle")

urlpatterns = [
    path("people/", views.PeopleView.as_view(), name="find"),
    path("people/", include(router.urls)),
    path("people/guests/<uuid:item>/", views.GuestsView.as_view(), name="guests"),
    path("people/door/<uuid:pk>/", views.DoorView.as_view(), name="door"),
]
