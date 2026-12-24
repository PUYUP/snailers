from typing import Any

from rest_framework import serializers

from apps.modules.registry import Module, Status


class ModuleSerializer(serializers.Serializer[Any]):
    slug = serializers.ChoiceField(Module.choices)
    name = serializers.CharField()
    status = serializers.ChoiceField(
        Status.choices,
        help_text="available: open. coming_soon: its app isn't out yet.",
    )
