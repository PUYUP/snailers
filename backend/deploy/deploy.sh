#!/usr/bin/env bash
# Runs ON THE SERVER, inside the deploy directory (compose.yaml, Caddyfile, .env).
#
#   ./deploy.sh build          build the image from this checkout (after `git pull`) and deploy it
#   ./deploy.sh deploy <tag>   pull image <tag>, run migrations, roll services
#   ./deploy.sh rollback       redeploy the previously deployed tag
#   ./deploy.sh status         show services and the deployed tag
#   ./deploy.sh logs [svc]     follow logs
#   ./deploy.sh init <api-domain> <your-email>   first time: write .env, secrets included
#   ./deploy.sh check          try the database, storage, email, ... with this .env
#   ./deploy.sh backup         back up the database now (it also happens every six hours)
#   ./deploy.sh backups        list the backups
#   ./deploy.sh restore <name> put a backup back; everything newer is lost
#
# Migrations must be backward compatible (expand/contract): during a deploy, and after a
# rollback, the previous image runs against the new schema. Rollback never un-migrates.
set -euo pipefail
trap 'echo "✗ ${1:-command} failed at line ${LINENO}; check ./deploy.sh status / logs" >&2' ERR
cd "$(dirname "$0")"

[[ -f .env || "${1:-}" == init ]] || { echo "missing .env: ./deploy.sh init <api-domain> <your-email>" >&2; exit 1; }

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
  if ! fetch "$tag"; then
    restore "$previous"; exit 1
  fi

  echo "→ migrating"
  if ! compose run --rm migrate; then
    echo "✗ migration failed; services were not restarted" >&2
    restore "$previous"; exit 1
  fi

  echo "→ starting"
  compose up -d --remove-orphans --wait --wait-timeout 180
  renew_caddy

  [[ -n "$previous" && "$previous" != "$tag" ]] && echo "PREVIOUS_TAG=${previous}" > .previous.env
  # Only what was built here: other apps may live on this server too.
  docker image prune -f --filter "label=app=snailog" >/dev/null
  echo "✓ deployed ${tag}"
}

# Caddy reads its Caddyfile only as it starts: once more if that changed, and is right.
renew_caddy() {
  compose exec -T caddy cat /etc/caddy/Caddyfile 2>/dev/null | cmp -s - Caddyfile && return
  echo "→ new Caddyfile"
  compose run --rm --no-deps caddy caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1 \
    || { echo "✗ the Caddyfile has a mistake; Caddy goes on with the old one" >&2; return 1; }
  compose up -d --no-deps --force-recreate --wait caddy
}

# An image built here isn't in any registry.
fetch() { docker image inspect "$(image):$1" >/dev/null 2>&1 || compose pull --quiet api; }

image() { sed -n 's/^IMAGE=//p' .env; }

build() {
  local tag name
  name="$(image)"
  tag="sha-$(git rev-parse --short=12 HEAD)"
  # What's changed by hand gets a name of its own, so a rollback finds the real one.
  [[ -z "$(git status --porcelain -- ..)" ]] || tag="${tag}-$(date +%Y%m%d%H%M%S)"
  echo "→ building ${tag}"
  docker build --target runtime --label app=snailog --build-arg APP_RELEASE="$tag" -t "${name}:${tag}" ..
  deploy "$tag"
  # Keep this one and the one to roll back to.
  local keep
  keep="$(sed -n 's/^PREVIOUS_TAG=//p' .previous.env 2>/dev/null || true)"
  docker image ls "$name" --format '{{.Tag}}' | while read -r old; do
    [[ "$old" == "$tag" || "$old" == "$keep" ]] || docker image rm "${name}:${old}" >/dev/null || true
  done
}

restore() {
  if [[ -n "${1:-}" ]]; then echo "IMAGE_TAG=$1" > .release.env; else rm -f .release.env; fi
}

manage() { compose run --rm --no-deps -T worker python manage.py "$@"; }

init() {
  local domain="${1:?usage: deploy.sh init <api-domain> <your-email>}" email="${2:?and your email}"
  [[ ! -e .env ]] || { echo "there is a .env already; it holds secrets, so it stays" >&2; exit 1; }
  local db_password jwt
  db_password="$(openssl rand -hex 24)"
  # One line, its line breaks written as \n.
  jwt="$(openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 2>/dev/null \
    | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }')"
  (
    umask 077
    while IFS= read -r line; do
      case "$line" in
        API_DOMAIN=*) line="API_DOMAIN=${domain}" ;;
        ACME_EMAIL=*) line="ACME_EMAIL=${email}" ;;
        DJANGO_ALLOWED_HOSTS=*) line="DJANGO_ALLOWED_HOSTS=${domain}" ;;
        CSRF_TRUSTED_ORIGINS=*) line="CSRF_TRUSTED_ORIGINS=https://${domain}" ;;
        DJANGO_SECRET_KEY=*) line="DJANGO_SECRET_KEY=$(openssl rand -hex 32)" ;;
        DJANGO_ADMIN_URL=*) line="DJANGO_ADMIN_URL=admin-$(openssl rand -hex 6)/" ;;
        JWT_PRIVATE_KEY=*) line="JWT_PRIVATE_KEY='${jwt}'" ;;
        "# COMPOSE_PROFILES="*) line="COMPOSE_PROFILES=datastores" ;;
        "# POSTGRES_PASSWORD="*) line="POSTGRES_PASSWORD=${db_password}" ;;
        DATABASE_URL=*) line="DATABASE_URL=postgres://snailstamp:${db_password}@postgres:5432/snailstamp" ;;
        REDIS_URL=*) line="REDIS_URL=redis://redis:6379/0" ;;
      esac
      printf '%s\n' "$line"
    done < .env.example > .env
  )
  echo "✓ .env written. Still to fill in: EMAIL_URL, DEFAULT_FROM_EMAIL, MEDIA_S3_*,"
  echo "  BACKUP_S3_BUCKET, LEGAL_OPERATOR, SUPPORT_EMAIL. Then: ./deploy.sh build, ./deploy.sh check"
}

restore_backup() {
  local name="${1:?usage: deploy.sh restore <name>, one of ./deploy.sh backups}" answer
  read -r -p "This replaces the whole database with ${name}. Type the name again: " answer
  [[ "$answer" == "$name" ]] || { echo "nothing changed" >&2; exit 1; }
  echo "→ keeping a copy of how it is now"
  manage backup
  compose stop api realtime worker videos beat
  # Whatever happens, the app comes back: a restore that fails changed nothing.
  manage backup --restore "$name" || { compose up -d; exit 1; }
  compose run --rm migrate # the backup may be older than this release
  compose up -d --wait --wait-timeout 180
}

case "${1:-}" in
  init) init "${2:-}" "${3:-}" ;;
  check) manage check_production ;;
  backup) manage backup ;;
  backups) manage backup --list ;;
  restore) restore_backup "${2:-}" ;;
  build) build ;;
  deploy) deploy "${2:-}" ;;
  rollback)
    previous="$(sed -n 's/^PREVIOUS_TAG=//p' .previous.env 2>/dev/null || true)"
    [[ -n "$previous" ]] || { echo "no previous release recorded" >&2; exit 1; }
    echo "→ rolling back to ${previous}"
    echo "IMAGE_TAG=${previous}" > .release.env
    fetch "$previous"
    compose up -d --remove-orphans --wait --wait-timeout 180
    echo "✓ rolled back to ${previous} (run deploy again to roll forward)" ;;
  status) echo "deployed: $(current_tag)"; compose ps ;;
  logs) shift; compose logs -f --tail 200 "$@" ;;
  *) sed -n '2,17p' "$0"; exit 1 ;;
esac
