# snailog monorepo task runner. `make help` lists everything.
SHELL := /bin/bash
.DEFAULT_GOAL := help

BACKEND  := backend
MOBILE   := mobile
API_PKG  := $(MOBILE)/packages/snailog_api
CORE     := $(MOBILE)/packages/snailog_core
# One app per hobby on one backend: `make run APP=journal` (apps live in mobile/apps/).
APP      ?= journal
APP_DIR  := $(MOBILE)/apps/$(APP)
APPS     := $(wildcard $(MOBILE)/apps/*)
OPENAPI  := openapi
MANAGE   := cd $(BACKEND) && uv run python manage.py
# Specs are always exported with the deterministic test settings (no DEBUG-only
# auth classes etc.), so every machine and CI produce byte-identical files.
SPEC_MANAGE := cd $(BACKEND) && DJANGO_SETTINGS_MODULE=config.settings.test uv run python manage.py
FLUTTER_ENV ?= dev

.PHONY: help
help: ## Show this help
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

# ---------------------------------------------------------------- setup ----
.PHONY: setup
setup: ## First-time setup: deps, .env files, git hooks
	cd $(BACKEND) && uv sync
	cd $(BACKEND) && uv run python scripts/bootstrap_env.py
	@for app in $(APPS); do test -f $$app/env/dev.json || cp $$app/env/dev.example.json $$app/env/dev.json; done
	cd $(MOBILE) && flutter pub get
	cd $(BACKEND) && uv run pre-commit install --config ../.pre-commit-config.yaml

.PHONY: jwt-key
jwt-key: ## Print a new RS256 JWT_PRIVATE_KEY line for an .env file
	@cd $(BACKEND) && uv run python scripts/gen_jwt_key.py

# --------------------------------------------------------- infrastructure --
.PHONY: up down logs
up: ## Start postgres, redis, mailpit (docker compose)
	docker compose up -d --wait postgres redis mailpit
down: ## Stop local infrastructure
	docker compose down
logs: ## Tail infrastructure logs
	docker compose logs -f

# ---------------------------------------------------------------- backend --
.PHONY: dev worker migrate migrations superuser shell
dev: ## Run the API and live WebSockets (ASGI, auto-reload) on 0.0.0.0:8000
	cd $(BACKEND) && DJANGO_SETTINGS_MODULE=config.settings.local uv run uvicorn config.asgi:application --host 0.0.0.0 --port 8000 --reload
worker: ## Run a Celery worker
	cd $(BACKEND) && uv run celery -A config worker -Q celery,videos -l info
migrate: ## Apply database migrations
	$(MANAGE) migrate
migrations: ## Create new migrations
	$(MANAGE) makemigrations
superuser: ## Create an admin user
	$(MANAGE) createsuperuser
shell: ## Django shell
	$(MANAGE) shell

# ------------------------------------------------- backend <-> mobile sync --
.PHONY: schema client messages sync watch check-sync smoke
schema: ## Export specs into openapi/: api.<version>.yaml per API version + auth.yaml
	$(SPEC_MANAGE) export_openapi --dir ../$(OPENAPI)

client: ## Regenerate the Dart client from openapi/ (no build_runner needed)
	cd $(API_PKG) && dart run swagger_parser

messages: ## Server texts changed in locale/? Compile them
	cd $(BACKEND) && for po in locale/*/LC_MESSAGES/django.po; do \
		msgfmt --check-format -o "$${po%.po}.mo" "$$po" || exit 1; done

sync: schema client ## Backend changed? Re-export specs + regenerate Dart client
	@echo "✓ openapi/ and $(API_PKG) are in sync with the backend"

watch: ## Auto-run `make sync` whenever backend Python code changes
	$(BACKEND)/.venv/bin/watchfiles --filter python --target-type command \
		"make sync" $(BACKEND)/apps $(BACKEND)/config

check-sync: ## Fail if specs or the Dart client are stale (used in CI/hooks)
	$(MAKE) schema
	git diff --exit-code -- $(OPENAPI) || (echo "✗ openapi/ is stale: run 'make sync' and commit" && exit 1)
	cd $(API_PKG) && dart run swagger_parser --check
	$(MAKE) site
	git diff --exit-code -- site/public || (echo "✗ site/public is stale: run 'make site' and commit" && exit 1)

smoke: ## E2E: generated Dart client vs running backend (needs `make up` + `make dev`)
	cd $(API_PKG) && dart run tool/smoke.dart

# ----------------------------------------------------------------- mobile --
.PHONY: run android-reverse
run: ## flutter run an app (APP=journal) with its env/$(FLUTTER_ENV).json (dev|staging|prod)
	cd $(APP_DIR) && flutter run --dart-define-from-file=env/$(FLUTTER_ENV).json
.PHONY: run-web
run-web: ## Run an app (APP=journal) in Chrome on :5000 for quick functional testing
	cd $(APP_DIR) && flutter run -d chrome --web-port 5000 --dart-define-from-file=env/$(FLUTTER_ENV).json
android-reverse: ## Let an Android emulator/USB device reach localhost:8000
	adb reverse tcp:8000 tcp:8000

# --------------------------------------------------------------- release ----
.PHONY: upload-key release-android release-web _prod-env
upload-key: ## Make the key that signs an app (APP=journal) for Google Play, once
	@mobile/tool/upload_key.sh $(APP_DIR)/android

_prod-env:
	@test -f $(APP_DIR)/env/prod.json || { echo "missing $(APP_DIR)/env/prod.json: copy prod.example.json"; exit 1; }

release-android: _prod-env ## The bundle to upload to Google Play
	@test -f $(APP_DIR)/android/key.properties || { echo "no key to sign it with: make upload-key"; exit 1; }
	cd $(APP_DIR) && flutter build appbundle --release --dart-define-from-file=env/prod.json --dart-define=JOURNAL_CANVAS=true

release-web: _prod-env ## The web app, in build/web: any static host will do
	cd $(APP_DIR) && flutter build web --release --dart-define-from-file=env/prod.json

# ---------------------------------------------------------- quality gates --
# Not what a build leaves in build/: other people's code.
OUR_DART := $(foreach part,lib test tool,packages/snailog_core/$(part)) apps/*/lib apps/*/test

.PHONY: test test-backend test-mobile lint fmt check
test: test-backend test-mobile ## Run all tests

test-backend: ## Backend tests with coverage
	cd $(BACKEND) && uv run pytest --cov --cov-report=term-missing

test-mobile: ## Dart client, shared core and every app's tests
	cd $(API_PKG) && dart test
	cd $(CORE) && flutter test
	@for app in $(APPS); do (cd $$app && flutter test) || exit 1; done

lint: ## Static analysis for everything
	cd $(BACKEND) && uv run ruff check . && uv run ruff format --check . && uv run mypy .
	$(MANAGE) makemigrations --check --dry-run
	cd $(API_PKG) && dart analyze
	cd $(MOBILE) && dart format --line-length 100 --output=none --set-exit-if-changed $(OUR_DART)
	cd $(MOBILE) && flutter analyze packages/snailog_core apps

fmt: ## Auto-format everything
	cd $(BACKEND) && uv run ruff check --fix . && uv run ruff format .
	cd $(MOBILE) && dart format --line-length 100 $(OUR_DART)

check: lint test check-sync ## Everything CI runs

# ---------------------------------------------------------- snailog.com --
.PHONY: site site-preview site-soon site-deploy web-looks
web-looks: ## Draw the app's washi, papers and stickers for the pages on the web
	cd $(CORE) && flutter test tool/web_looks.dart
site: ## Build snailog.com (site/) into site/public
	cd $(BACKEND) && uv run python ../site/build.py
site-preview: site ## snailog.com on http://localhost:4100
	python3 -m http.server 4100 --directory site/public
site-soon: ## The same with what isn't out yet, on http://localhost:4101 (VIDEO=1: the video too)
	cd $(BACKEND) && DIGITAL=1 VIDEO=$(VIDEO) OUT=/tmp/snailog-soon uv run python ../site/build.py
	python3 -m http.server 4101 --directory /tmp/snailog-soon
site-deploy: site ## Put snailog.com on Cloudflare Workers (asks to sign in the first time)
	cd site && npx wrangler@4 deploy
	cd site/www && npx wrangler@4 deploy
