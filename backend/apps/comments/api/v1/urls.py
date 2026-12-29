"""Comments REST API v1: /api/v1/feed/<item>/comments/ and /api/v1/feed/comments/<comment>/."""

from django.urls import path

from apps.comments.api.v1 import views

app_name = "comments"

_of_item = views.CommentsOnItemViewSet
_one = views.CommentViewSet

urlpatterns = [
    path(
        "feed/<uuid:item>/comments/",
        _of_item.as_view({"get": "list", "post": "create"}),
        name="on-item",
    ),
    path(
        "feed/<uuid:item>/comments/people/",
        _of_item.as_view({"get": "people"}, pagination_class=None),
        name="people",
    ),
    path("feed/<uuid:item>/comments/who/", _of_item.as_view({"put": "who"}), name="who"),
    path(
        "feed/comments/<uuid:id>/",
        _one.as_view({"get": "retrieve", "patch": "partial_update", "delete": "destroy"}),
        name="comment",
    ),
    path(
        "feed/comments/<uuid:id>/like/",
        _one.as_view({"post": "like", "delete": "like"}),
        name="like",
    ),
    path(
        "feed/comments/<uuid:id>/hide/",
        _one.as_view({"post": "hide", "delete": "hide"}),
        name="hide",
    ),
    path(
        "feed/comments/<uuid:id>/pin/", _one.as_view({"post": "pin", "delete": "pin"}), name="pin"
    ),
    path("feed/comments/<uuid:id>/report/", _one.as_view({"post": "report"}), name="report"),
]
