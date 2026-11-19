"""Create backend/.env from .env.example with fresh secrets (no-op if .env exists)."""

import secrets
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
env_file = root / ".env"
if env_file.exists() and env_file.read_text().strip():
    print(f"{env_file} already exists, leaving it untouched")
    sys.exit(0)

jwt_line = subprocess.check_output(
    [sys.executable, str(root / "scripts/gen_jwt_key.py")], text=True
).strip()
lines = []
for line in (root / ".env.example").read_text().splitlines():
    if line.startswith("DJANGO_SECRET_KEY="):
        line = f"DJANGO_SECRET_KEY={secrets.token_urlsafe(50)}"
    elif line.startswith("JWT_PRIVATE_KEY="):
        line = jwt_line
    lines.append(line)
env_file.write_text("\n".join(lines) + "\n")
print(f"Wrote {env_file}")
