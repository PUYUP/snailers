from io import StringIO
from pathlib import Path

from django.conf import settings
from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandParser


def api_versions() -> tuple[str, ...]:
    return tuple(settings.REST_FRAMEWORK["ALLOWED_VERSIONS"])


class Command(BaseCommand):
    help = (
        "Export every published OpenAPI document into a directory: "
        "api.<version>.yaml for each REST_FRAMEWORK ALLOWED_VERSIONS entry, plus auth.yaml. "
        "Specs of versions that are no longer allowed are removed."
    )

    def add_arguments(self, parser: CommandParser) -> None:
        parser.add_argument("--dir", required=True, help="Output directory (e.g. ../openapi)")

    def handle(self, *args: object, **options: str) -> None:
        out = Path(options["dir"])
        out.mkdir(parents=True, exist_ok=True)
        quiet = StringIO()

        wanted = set()
        for version in api_versions():
            target = out / f"api.{version}.yaml"
            call_command(
                "spectacular",
                "--api-version",
                version,
                "--file",
                str(target),
                "--validate",
                "--fail-on-warn",
                stdout=quiet,
            )
            wanted.add(target.name)
            self.stdout.write(f"Wrote {target}")

        for stale in out.glob("api.*.yaml"):
            if stale.name not in wanted:
                stale.unlink()
                self.stdout.write(self.style.WARNING(f"Removed retired {stale}"))

        call_command("export_auth_schema", "--file", str(out / "auth.yaml"), stdout=quiet)
        self.stdout.write(f"Wrote {out / 'auth.yaml'}")
