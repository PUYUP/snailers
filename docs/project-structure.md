# Struktur proyek

Monorepo untuk **snailstamp**: REST API (Django 6.1 + DRF + django-allauth headless, PostgreSQL)
dan aplikasi mobile (Flutter 3.50). Kontrak antara keduanya adalah file OpenAPI di `openapi/`,
dan client Dart **di-generate** dari file itu, bukan ditulis tangan.

```
.
├── backend/                     Django project (uv, Python 3.14)
│   ├── config/settings/         base · local · test · production
│   ├── apps/core/               base models, pagination, health, email via Celery, export spec
│   ├── apps/users/              custom User (email-only, UUIDv7), /api/v1/users/me/
│   ├── apps/collection/         koleksi: item, stok, pemakaian, ledger (docs/collection.md)
│   ├── deploy/                  ← SATU-SATUNYA yang dikirim ke server (compose, Caddy, deploy.sh)
│   └── tests/
├── openapi/                     ← KONTRAK (di-generate, di-commit, di-review di PR)
│   ├── api.v1.yaml              domain API per versi (drf-spectacular; nanti api.v2.yaml, ...)
│   └── auth.yaml                auth flows  (django-allauth headless, app client + JWT)
├── mobile/                      Flutter app (Riverpod, go_router, Dio)
│   ├── env/*.example.json       config per environment (--dart-define-from-file)
│   └── packages/snailstamp_api/ client Dart hasil generate (swagger_parser, tanpa build_runner)
├── docs/                        dokumentasi (kamu di sini)
├── docker-compose.yml           infrastruktur DEV saja (postgres, redis, mailpit); tidak pernah di-deploy
├── Makefile                     semua perintah: `make help`
└── .github/workflows/           ci.yml · backend-checks.yml (reusable) · deploy-backend.yml
```

Lihat juga: [api-contract.md](api-contract.md) untuk alur `openapi/` → client Dart, dan
[deployment.md](deployment.md) untuk isi `backend/deploy/`.
