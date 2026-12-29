from typing import Any

from rest_framework import serializers

from apps.core.media import signed_url
from apps.export.tables import File


class ExportFileSerializer(serializers.Serializer[File]):
    path = serializers.CharField(help_text="Where it belongs in the ZIP.")
    url = serializers.SerializerMethodField(help_text="Signed; good for some hours.")

    def get_url(self, file: File) -> str:
        return signed_url(file.file, self.context.get("request")) or ""


class ExportPartSerializer(serializers.Serializer[Any]):
    table = serializers.CharField(help_text="Whose rows these are; a table can have many parts.")
    columns = serializers.ListField(child=serializers.CharField(), help_text="Their names.")
    rows = serializers.ListField(
        child=serializers.ListField(child=serializers.CharField(allow_blank=True)),
        help_text="Times are in UTC, like 2026-12-29T03:00:00Z.",
    )
    files = ExportFileSerializer(many=True)
    next = serializers.CharField(
        allow_null=True, help_text="What to ask for next, with `after`; null after the last."
    )
    total = serializers.IntegerField(
        allow_null=True, help_text="Of the first part: how many rows there are in all."
    )
