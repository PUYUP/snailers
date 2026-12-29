"""The copies of the database. That it can be put back is tried for real on the
production stack (docs/deployment.md); here: what's asked of the tools and the bucket."""

import datetime as dt

import pytest
from django.core.management import CommandError, call_command

from apps.core import backups
from apps.core.tasks import back_up_database


class Bucket:
    def __init__(self) -> None:
        self.files: dict[str, bytes] = {}

    def upload_file(self, path, bucket, key):
        with open(path, "rb") as file:
            self.files[key] = file.read()

    def download_file(self, bucket, key, path):
        with open(path, "wb") as file:
            file.write(self.files[key])

    def get_paginator(self, _):
        return self

    def paginate(self, **_):
        at = dt.datetime.now(dt.UTC)
        yield {
            "Contents": [
                {"Key": key, "Size": len(body), "LastModified": at}
                for key, body in self.files.items()
            ]
        }


@pytest.fixture
def bucket(settings, monkeypatch):
    settings.BACKUP_S3 = {**settings.BACKUP_S3, "bucket": "backups"}
    bucket = Bucket()
    monkeypatch.setattr(backups, "_bucket", lambda: (bucket, "backups"))
    return bucket


def test_a_copy_is_made_listed_and_put_back(bucket, monkeypatch, capsys):
    ran = []

    def run(*command):
        ran.append(command[0])
        path = next(part for part in command if part.startswith("--file=")).removeprefix("--file=")
        if command[0] == "pg_dump":
            with open(path, "wb") as file:
                file.write(b"everything")
        elif command[0] == "pg_restore":
            with open(command[-1], "rb") as copy, open(path, "wb") as script:
                script.write(copy.read() + b" as SQL")
        else:
            # All of it or nothing, and nothing of what's there stays.
            assert "--single-transaction" in command
            assert "--set=ON_ERROR_STOP=1" in command
            assert command.index("--command=DROP SCHEMA public CASCADE") < len(command) - 1
            assert command[-1] == f"--file={path}"
            with open(path, "rb") as file:
                assert file.read() == b"everything as SQL"

    monkeypatch.setattr(backups, "_run", run)
    monkeypatch.setattr(backups.connections, "close_all", lambda: None)
    back_up_database()
    (name,) = [backup.name for backup in backups.newest()]
    call_command("backup", "--list")
    assert name in capsys.readouterr().out
    call_command("backup", "--restore", name)
    assert ran == ["pg_dump", "pg_restore", "psql"]


def test_a_failed_copy_is_never_kept(bucket, monkeypatch):
    def fail(*command):
        raise RuntimeError("pg_dump failed: no space left")

    monkeypatch.setattr(backups, "_run", fail)
    with pytest.raises(RuntimeError):
        backups.back_up()
    assert bucket.files == {}


def test_without_a_bucket_nothing_happens(settings, monkeypatch):
    settings.BACKUP_S3 = {**settings.BACKUP_S3, "bucket": ""}
    monkeypatch.setattr(backups, "_run", lambda *_: pytest.fail("ran"))
    back_up_database()
    with pytest.raises(CommandError):
        call_command("backup")
