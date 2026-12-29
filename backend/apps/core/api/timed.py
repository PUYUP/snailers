"""What was done on a phone without a connection is told later, with the time it was done."""

import datetime as dt
from typing import Any

from django.utils import timezone
from rest_framework import serializers


class ClientTimed(serializers.Serializer[Any]):
    occurred_at = serializers.DateTimeField(
        required=False, help_text="When it happened (device clock). Defaults to now."
    )

    def validate_occurred_at(self, value: dt.datetime) -> dt.datetime:
        """No later than now, whatever the clock of the phone says."""
        return min(value, timezone.now())
