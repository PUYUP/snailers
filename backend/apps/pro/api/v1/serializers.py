from typing import Any

from rest_framework import serializers


class ProSerializer(serializers.Serializer[Any]):
    """Everything but `on_sale`, `member` and `customer` is about a running membership."""

    on_sale = serializers.BooleanField(help_text="False: everyone has everything.")
    member = serializers.BooleanField()
    customer = serializers.UUIDField(help_text="Who I am to the store: the app user id.")
    until = serializers.DateTimeField(allow_null=True)
    renews = serializers.BooleanField(help_text="False: it ends at `until`.")
    trial = serializers.BooleanField()
    plan = serializers.CharField(help_text="`monthly` or `yearly`; empty: neither.")
    store = serializers.CharField(
        help_text="Where it was bought (`play_store`, `app_store`, …); empty: a gift."
    )
