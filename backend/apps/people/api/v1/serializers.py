from typing import Any

from django.utils.translation import gettext as _
from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from apps.collection.models import Item
from apps.feed.api.v1.serializers import AuthorSerializer
from apps.people import queries, services
from apps.people.models import Circle

FEW = 5  # faces on a circle's row
PAGE = 100  # guests in one answer


class PersonSerializer(AuthorSerializer):
    is_following = serializers.BooleanField(help_text="I follow them.")
    follows_me = serializers.BooleanField()


class GuestsSerializer(serializers.Serializer[Any]):
    asking = AuthorSerializer(
        many=True, help_text=f"Want to come in: the first {PAGE}, who asked first comes first."
    )
    asking_count = serializers.IntegerField(help_text="All of them.")
    let_in = AuthorSerializer(
        many=True, help_text=f"{PAGE} of them, from `offset` on; the last one first."
    )
    let_in_count = serializers.IntegerField(help_text="All of them, whatever `q` says.")


class ChooseSerializer(serializers.Serializer[Any]):
    """Only what's sent changes."""

    add = serializers.ListField(
        child=serializers.CharField(max_length=40),
        required=False,
        max_length=services.MOST_GUESTS,
        help_text="Usernames, of who asks or anybody else. Who isn't there any more is left out.",
    )
    add_all = serializers.BooleanField(
        required=False, default=False, help_text="Everyone who asks now."
    )
    take_off = serializers.ListField(
        child=serializers.CharField(max_length=40),
        required=False,
        max_length=services.MOST_GUESTS,
        help_text="Usernames: those who ask aren't let in, and the others not any more.",
    )


class DoorSerializer(serializers.Serializer[Any]):
    """All that's told of something to who may not see it: whose it is."""

    item_id = serializers.UUIDField(source="item.pk")
    author = AuthorSerializer(source="item.owner")
    visibility = serializers.ChoiceField(Item.Visibility.choices, source="item.visibility")
    state = serializers.ChoiceField(
        services.STATES,
        help_text="open: I may see it. shut: I can ask (`selected`) or follow (`followers`). "
        "asking: I asked. refused: I wasn't let in.",
    )
    live_session_id = serializers.SerializerMethodField(help_text="While it's being made live.")

    @extend_schema_field(serializers.UUIDField(allow_null=True))
    def get_live_session_id(self, door: services.Door) -> Any:
        return door.live.pk if door.live else None


class CircleSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField()
    name = serializers.CharField()
    count = serializers.SerializerMethodField()
    people = serializers.SerializerMethodField(
        help_text=f"In the list the first {FEW}; everyone in the answer about one."
    )

    def to_representation(self, circle: Circle) -> Any:
        if "firsts" in self.context:
            self.how_many, self.who = self.context["firsts"].get(circle.pk, (0, []))
        else:
            self.who = list(queries.in_circle(circle, self.context["request"].user))
            self.how_many = len(self.who)
        return super().to_representation(circle)

    def get_count(self, circle: Circle) -> int:
        return self.how_many

    @extend_schema_field(PersonSerializer(many=True))
    def get_people(self, circle: Circle) -> Any:
        return PersonSerializer(self.who, many=True, context=self.context).data


class SaveCircleSerializer(serializers.Serializer[Any]):
    id = serializers.UUIDField(
        required=False, help_text="Client-generated UUIDv7 of a new one (optional)."
    )
    name = serializers.CharField(max_length=60, required=False)
    add = serializers.ListField(
        child=serializers.CharField(max_length=40),
        required=False,
        max_length=services.MOST_IN_CIRCLE,
        help_text="Usernames.",
    )
    take_off = serializers.ListField(
        child=serializers.CharField(max_length=40),
        required=False,
        max_length=services.MOST_IN_CIRCLE,
        help_text="Usernames.",
    )

    def validate(self, circle: dict[str, Any]) -> dict[str, Any]:
        if self.context.get("new") and not circle.get("name"):
            raise serializers.ValidationError({"name": [_("Give the group a name.")]})
        return circle
