from typing import Any

from rest_framework import serializers

from apps.modules.registry import Module, Status


class ModuleSerializer(serializers.Serializer[Any]):
    slug = serializers.ChoiceField(Module.choices)
    name = serializers.CharField()
    status = serializers.ChoiceField(
        Status.choices,
        help_text="available: open. coming_soon: shown on home, nothing to make in it yet.",
    )
    hidden = serializers.BooleanField(help_text="Taken off home by this user (Settings).")


class ModuleUpdateSerializer(serializers.Serializer[Any]):
    hidden = serializers.BooleanField()
