"""Comments REST API v1."""

import uuid
from typing import Any, cast

from django.db.models import QuerySet
from django.shortcuts import get_object_or_404
from django.utils.translation import gettext as _
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status, viewsets
from rest_framework.exceptions import PermissionDenied, ValidationError
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import BaseThrottle, UserRateThrottle

from apps.collection.models import Item
from apps.comments import queries, services
from apps.comments.api.v1.serializers import (
    ChangeCommentSerializer,
    CommentLikesSerializer,
    CommentSerializer,
    CommentThreadSerializer,
    NewCommentSerializer,
    WhoCommentsSerializer,
)
from apps.comments.models import Comment
from apps.core.api.pagination import CursorPagination
from apps.feed.api.v1.serializers import AuthorSerializer, ReportSerializer
from apps.feed.api.v1.views import send_report
from apps.feed.queries import openable_creations
from apps.users.models import User


def _me(request: Request) -> User:
    return cast(User, request.user)


class CommentsAtOnce(UserRateThrottle):
    """Nobody has this much to say in a minute."""

    scope = "comments"


class CommentsInADay(UserRateThrottle):
    scope = "comments_in_a_day"


ORDERS = {
    "top": ("-rank", "-id"),
    "recent": ("-created_at", "-id"),
    # Replies: a conversation is read from its beginning.
    "replies": ("created_at", "id"),
}


class CommentPagination(CursorPagination):
    """A page of comments. `more` goes along with it: what the view knows about these."""

    more: dict[str, Any]

    def get_ordering(self, request: Request, queryset: QuerySet[Any], view: Any) -> tuple[str, ...]:
        return ORDERS[view.order]

    def get_paginated_response(self, data: Any) -> Response:
        response = super().get_paginated_response(data)
        response.data |= self.more
        return response

    def get_paginated_response_schema(self, schema: dict[str, Any]) -> dict[str, Any]:
        described = super().get_paginated_response_schema(schema)
        described["properties"] |= {
            "replies": {**schema, "description": "The first few under those, by `parent_id`."},
            "hidden_count": {
                "type": "integer",
                "description": "On the first page, for the maker: how many they hid.",
            },
        }
        return described


@extend_schema(tags=["comments"])
class CommentsOnItemViewSet(viewsets.GenericViewSet[Comment]):
    """What's said about one creation or page."""

    queryset = Comment.objects.none()  # for schema generation
    serializer_class = CommentSerializer
    pagination_class = CommentPagination
    filter_backends = ()
    order = "top"

    def get_throttles(self) -> list[BaseThrottle]:
        some = [CommentsAtOnce(), CommentsInADay()] if self.action == "create" else []
        return [*super().get_throttles(), *some]

    def _item(self) -> Item:
        items = openable_creations(_me(self.request)).select_related("owner__profile")
        return get_object_or_404(items, pk=self.kwargs["item"])

    @extend_schema(
        summary="What's said about a creation, or the replies to a comment (parent)",
        parameters=[
            OpenApiParameter(
                "sort",
                str,
                enum=["top", "recent"],
                description="Those about the creation: the best first (default), or the newest."
                " Replies come oldest first.",
            ),
            OpenApiParameter("parent", uuid.UUID, description="The replies to this one."),
            OpenApiParameter(
                "hidden", bool, description="For the maker: those they hid, the newest first."
            ),
        ],
    )
    def list(self, request: Request, item: uuid.UUID) -> Response:
        me, about, params = _me(request), self._item(), request.query_params
        parent, only_hidden = _uuid(params.get("parent")), params.get("hidden") in ("true", "1")
        self.order = params.get("sort") or "top"
        if self.order not in ("top", "recent"):
            raise ValidationError({"sort": [f"Not a way to sort: {self.order!r}."]})
        counted = 0
        if only_hidden:
            if about.owner_id != me.pk:
                raise PermissionDenied()
            self.order, comments = "recent", queries.hidden_on(about, me)
        elif parent:
            self.order = "replies"
            get_object_or_404(queries.by_itself(me).filter(item=about), pk=parent)
            comments = queries.seen_by(me).filter(parent=parent)
        else:
            comments = queries.seen_by(me).filter(item=about, parent__isnull=True)
            if about.owner_id == me.pk and "cursor" not in params:
                counted = queries.hidden_on(about, me).count()
        page = self.paginate_queryset(queries.for_reading(comments, me)) or []
        context = self.get_serializer_context()
        replies = queries.first_replies(page, me)
        cast(CommentPagination, self.paginator).more = {
            "replies": CommentSerializer(replies, many=True, context=context).data,
            "hidden_count": counted,
        }
        return self.get_paginated_response(CommentSerializer(page, many=True, context=context).data)

    @extend_schema(
        summary="Say something about it, or reply (parent)",
        request=NewCommentSerializer,
        responses={201: CommentSerializer},
    )
    def create(self, request: Request, item: uuid.UUID) -> Response:
        me, about = _me(request), self._item()
        serializer = NewCommentSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        with_follows = Item.objects.annotate(**queries.follows(me)).select_related("owner__profile")
        if not queries.can_comment(me, with_follows.get(pk=about.pk)):
            raise PermissionDenied(_("The maker chose who can comment here."))
        said = services.say(me, about, **serializer.validated_data)
        return Response(_shown(said.pk, request), status=status.HTTP_201_CREATED)

    @extend_schema(
        summary="Whom I can mention: those in the conversation first",
        parameters=[OpenApiParameter("q", str, description="How their handle or name begins.")],
        responses=AuthorSerializer(many=True),
    )
    def people(self, request: Request, item: uuid.UUID) -> Response:
        begins = request.query_params.get("q", "").strip().removeprefix("@").lower()[:30]
        found = queries.people_to_mention(_me(request), self._item(), begins)
        return Response(AuthorSerializer(found, many=True, context={"request": request}).data)

    @extend_schema(
        summary="Who may comment on this one of mine",
        request=WhoCommentsSerializer,
        responses=WhoCommentsSerializer,
    )
    def who(self, request: Request, item: uuid.UUID) -> Response:
        mine = Item.objects.filter(owner=_me(request), kind__in=Item.MADE)
        about = get_object_or_404(mine, pk=item)
        serializer = WhoCommentsSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.choose_who(about, serializer.validated_data["who_comments"])
        return Response(serializer.data)


def _uuid(value: str | None) -> uuid.UUID | None:
    if not value:
        return None
    try:
        return uuid.UUID(value)
    except ValueError as error:
        raise ValidationError({"parent": ["Not an id."]}) from error


def _shown(pk: uuid.UUID, request: Request) -> dict[str, Any]:
    comment = queries.for_reading(Comment.objects.filter(pk=pk), _me(request)).get()
    return dict(CommentSerializer(comment, context={"request": request}).data)


@extend_schema(tags=["comments"])
class CommentViewSet(viewsets.GenericViewSet[Comment]):
    """One comment."""

    queryset = Comment.objects.none()  # for schema generation
    serializer_class = CommentSerializer
    lookup_field = "id"
    pagination_class = None
    filter_backends = ()

    def get_queryset(self) -> QuerySet[Comment]:
        me = _me(self.request)
        there = queries.by_itself(me).filter(item__in=openable_creations(me).values("pk"))
        if self.action == "retrieve":
            return queries.for_reading(there, me)
        # Of an empty place there's nothing to like, change or report.
        return there.filter(deleted_at__isnull=True).select_related("item", "author")

    def _mine(self) -> Comment:
        comment = self.get_object()
        if comment.author_id != _me(self.request).pk:
            raise PermissionDenied()
        return comment

    @extend_schema(
        summary="One comment, with what it's a reply to", responses=CommentThreadSerializer
    )
    def retrieve(self, request: Request, id: uuid.UUID) -> Response:
        comment = self.get_object()
        above = queries.above(comment, _me(request))
        thread = {"item_id": comment.item_id, "above": above, "comment": comment}
        return Response(CommentThreadSerializer(thread, context={"request": request}).data)

    @extend_schema(
        summary="Change what I said, shortly after",
        request=ChangeCommentSerializer,
        responses=CommentSerializer,
    )
    def partial_update(self, request: Request, id: uuid.UUID) -> Response:
        comment = self._mine()
        serializer = ChangeCommentSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.edit(comment, **serializer.validated_data)
        return Response(_shown(comment.pk, request))

    @extend_schema(summary="Take back what I said", responses={204: None})
    def destroy(self, request: Request, id: uuid.UUID) -> Response:
        services.take_back(self._mine())
        return Response(status=status.HTTP_204_NO_CONTENT)

    @extend_schema(
        summary="Like (POST) or unlike (DELETE)",
        request=None,
        responses={200: CommentLikesSerializer},
    )
    def like(self, request: Request, id: uuid.UUID) -> Response:
        comment = self.get_object()
        services.like(_me(request), comment, on=request.method == "POST")
        shown = queries.for_reading(Comment.objects.filter(pk=comment.pk), _me(request)).get()
        return Response(CommentLikesSerializer(shown).data)

    @extend_schema(
        summary="On a creation of mine: hide it for everyone (POST), or show it again (DELETE)",
        request=None,
        responses={200: CommentSerializer},
    )
    def hide(self, request: Request, id: uuid.UUID) -> Response:
        comment = self.get_object()
        services.hide(_me(request), comment, on=request.method == "POST")
        return Response(_shown(comment.pk, request))

    @extend_schema(
        summary="On a creation of mine: keep it on top (POST), or not any more (DELETE)",
        request=None,
        responses={200: CommentSerializer},
    )
    def pin(self, request: Request, id: uuid.UUID) -> Response:
        comment = self.get_object()
        services.pin(_me(request), comment, on=request.method == "POST")
        return Response(_shown(comment.pk, request))

    @extend_schema(
        summary="Report to moderators (also hides it for me)",
        request=ReportSerializer,
        responses={204: None},
    )
    def report(self, request: Request, id: uuid.UUID) -> Response:
        return send_report(request, self.get_object(), self)
