"""The database, copied every night to a bucket of its own (Celery beat).

A copy is a `pg_dump` in its custom format: it only holds what was there at one moment,
and `restore` puts all of it back or nothing. How long copies are kept is a lifecycle rule
of the bucket (docs/deployment.md); photos aren't in here, they're in their own bucket.
"""

import logging
import os
import subprocess
import tempfile
from dataclasses import dataclass
from datetime import datetime
from typing import Any

import boto3
from django.conf import settings
from django.db import connections
from django.utils import timezone

logger = logging.getLogger(__name__)

PREFIX = "database/"


@dataclass(frozen=True)
class Backup:
    name: str
    size: int
    at: datetime


def is_configured() -> bool:
    return bool(settings.BACKUP_S3["bucket"])


def _bucket() -> tuple[Any, str]:
    where = settings.BACKUP_S3
    client = boto3.client(
        "s3",
        endpoint_url=where["endpoint_url"],
        region_name=where["region_name"],
        aws_access_key_id=where["access_key"],
        aws_secret_access_key=where["secret_key"],
        config=settings.MEDIA_CLIENT_CONFIG,
    )
    return client, str(where["bucket"])


def _run(*command: str) -> None:
    """A Postgres tool on our database. Its password goes in the environment, where no
    other process sees it."""
    db = settings.DATABASES["default"]
    env = {
        **os.environ,
        "PGHOST": str(db["HOST"]),
        "PGPORT": str(db["PORT"] or 5432),
        "PGUSER": str(db["USER"]),
        "PGPASSWORD": str(db["PASSWORD"]),
        "PGDATABASE": str(db["NAME"]),
    }
    if mode := db.get("OPTIONS", {}).get("sslmode"):
        env["PGSSLMODE"] = mode
    done = subprocess.run(command, env=env, capture_output=True, text=True)  # noqa: S603
    if done.returncode:
        raise RuntimeError(f"{command[0]} failed: {done.stderr.strip()[-2000:]}")


def back_up() -> Backup:
    client, bucket = _bucket()
    now = timezone.now()
    name = f"{now:%Y-%m-%dT%H%M%SZ}.dump"
    with tempfile.NamedTemporaryFile(suffix=".dump") as file:
        _run("pg_dump", "--format=custom", "--no-owner", "--no-acl", f"--file={file.name}")
        size = os.path.getsize(file.name)
        client.upload_file(file.name, bucket, PREFIX + name)
    logger.info("database backed up", extra={"backup": name, "bytes": size})
    return Backup(name, size, now)


def newest(limit: int = 40) -> list[Backup]:
    client, bucket = _bucket()
    pages = client.get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=PREFIX)
    found = [
        Backup(entry["Key"].removeprefix(PREFIX), entry["Size"], entry["LastModified"])
        for page in pages
        for entry in page.get("Contents", [])
    ]
    return sorted(found, key=lambda backup: backup.name, reverse=True)[:limit]


def restore(name: str) -> None:
    """Replaces what's in the database now. Nothing else may be using it."""
    client, bucket = _bucket()
    with tempfile.NamedTemporaryFile(suffix=".dump") as file:
        client.download_file(bucket, PREFIX + name, file.name)
        connections.close_all()
        _run(
            "pg_restore",
            "--clean",
            "--if-exists",
            "--no-owner",
            "--no-acl",
            "--single-transaction",
            f"--dbname={settings.DATABASES['default']['NAME']}",
            file.name,
        )
    logger.warning("database restored", extra={"backup": name})
