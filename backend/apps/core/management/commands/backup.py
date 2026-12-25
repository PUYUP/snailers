from typing import Any

from django.core.management.base import BaseCommand, CommandError, CommandParser

from apps.core import backups


class Command(BaseCommand):
    help = "Back up the database now, list the backups, or put one back."

    def add_arguments(self, parser: CommandParser) -> None:
        which = parser.add_mutually_exclusive_group()
        which.add_argument("--list", action="store_true", help="The newest backups.")
        which.add_argument(
            "--restore", metavar="NAME", help="Replace everything in the database with NAME."
        )

    def handle(self, *args: Any, **options: Any) -> None:
        if not backups.is_configured():
            raise CommandError("BACKUP_S3_BUCKET isn't set.")
        if options["list"]:
            for backup in backups.newest():
                self.stdout.write(f"{backup.name}  {backup.size / 1_000_000:.1f} MB")
        elif options["restore"]:
            backups.restore(options["restore"])
            self.stdout.write(f"✓ restored {options['restore']}")
        else:
            backup = backups.back_up()
            self.stdout.write(f"✓ {backup.name}  {backup.size / 1_000_000:.1f} MB")
