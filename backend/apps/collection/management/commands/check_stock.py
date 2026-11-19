from typing import Any

from django.core.management.base import BaseCommand, CommandParser

from apps.collection import services


class Command(BaseCommand):
    help = "Compare every stock cache with its ledger (stock movements); --fix repairs them."

    def add_arguments(self, parser: CommandParser) -> None:
        parser.add_argument("--fix", action="store_true", help="Reset caches to the ledger.")

    def handle(self, *args: Any, fix: bool, **options: Any) -> None:
        mismatches = services.check_stock(fix=fix)
        for m in mismatches:
            self.stdout.write(f"part {m['part']}: cached {m['cached']}, ledger {m['ledger']}")
        verdict = "repaired" if fix else "found"
        self.stdout.write(f"{len(mismatches)} mismatch(es) {verdict}.")
