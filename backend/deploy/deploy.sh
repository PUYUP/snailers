#!/usr/bin/env bash
# Runs ON THE SERVER, inside the deploy directory (compose.yaml, Caddyfile, .env).
#
#   ./deploy.sh deploy <tag>   pull image <tag>, run migrations, roll services
#   ./deploy.sh rollback       redeploy the previously deployed tag
#   ./deploy.sh status         show services and the deployed tag
#   ./deploy.sh logs [svc]     follow logs
#
# Migrations must be backward compatible (expand/contract): during a deploy, and after a
# rollback, the previous image runs against the new schema. Rollback never un-migrates.
set -euo pipefail
trap 'echo "✗ ${1:-command} failed at line ${LINENO}; check ./deploy.sh status / logs" >&2' ERR
cd "$(dirname "$0")"

[[ -f .env ]] || { echo "missing .env (copy .env.example)" >&2; exit 1; }

compose() { docker compose --env-file .env --env-file .release.env "$@"; }

current_tag() { sed -n 's/^IMAGE_TAG=//p' .release.env 2>/dev/null || true; }

deploy() {
  local tag="${1:?usage: deploy.sh deploy <image-tag>}"
  local previous
  previous="$(current_tag)"

  # Write the release file first so every compose call below resolves the new image;
  # restore() puts the old one back if anything fails before services are restarted.
  echo "IMAGE_TAG=${tag}" > .release.env

  echo "→ pulling ${tag}"
  if ! compose pull --quiet api realtime worker videos beat migrate caddy; then
    restore "$previous"; exit 1
  fi

  echo "→ migrating"
  if ! compose run --rm migrate; then
    echo "✗ migration failed; services were not restarted" >&2
    restore "$previous"; exit 1
  fi

  echo "→ starting"
  compose up -d --remove-orphans --wait --wait-timeout 180

  [[ -n "$previous" && "$previous" != "$tag" ]] && echo "PREVIOUS_TAG=${previous}" > .previous.env
  docker image prune -f --filter "until=168h" >/dev/null
  echo "✓ deployed ${tag}"
}

restore() {
  if [[ -n "${1:-}" ]]; then echo "IMAGE_TAG=$1" > .release.env; else rm -f .release.env; fi
}

case "${1:-}" in
  deploy) deploy "${2:-}" ;;
  rollback)
    previous="$(sed -n 's/^PREVIOUS_TAG=//p' .previous.env 2>/dev/null || true)"
    [[ -n "$previous" ]] || { echo "no previous release recorded" >&2; exit 1; }
    echo "→ rolling back to ${previous}"
    echo "IMAGE_TAG=${previous}" > .release.env
    compose pull --quiet api realtime worker videos beat
    compose up -d --remove-orphans --wait --wait-timeout 180
    echo "✓ rolled back to ${previous} (run deploy again to roll forward)" ;;
  status) echo "deployed: $(current_tag)"; compose ps ;;
  logs) shift; compose logs -f --tail 200 "$@" ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
