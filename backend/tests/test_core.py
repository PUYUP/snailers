import json
import logging

import pytest

from apps.core.jsonlog import JSONFormatter
from apps.users.models import User


def test_json_formatter_includes_extra_and_exception():
    try:
        raise ValueError("boom")
    except ValueError:
        record = logging.LogRecord("app", logging.ERROR, __file__, 1, "failed %s", ("x",), None)
        import sys

        record.exc_info = sys.exc_info()
    record.user_id = "u1"
    payload = json.loads(JSONFormatter().format(record))
    assert payload["msg"] == "failed x"
    assert payload["level"] == "ERROR"
    assert payload["user_id"] == "u1"
    assert "ValueError: boom" in payload["exc"]


@pytest.mark.django_db
def test_create_user_normalises_email():
    user = User.objects.create_user("Shelly@Example.COM", "pw-123456")
    assert user.email == "shelly@example.com"
    assert not user.is_staff
    assert user.check_password("pw-123456")


@pytest.mark.django_db
def test_create_superuser():
    admin = User.objects.create_superuser("root@example.com", "pw-123456")
    assert admin.is_staff
    assert admin.is_superuser


def test_create_user_requires_email():
    with pytest.raises(ValueError, match="Email is required"):
        User.objects.create_user("", "pw")
