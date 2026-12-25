# snailog

Monorepo untuk **snailog**: REST API (Django 6.1 + DRF + django-allauth headless, PostgreSQL)
dan aplikasi mobile (Flutter 3.50). Kontrak antara keduanya adalah file OpenAPI di `openapi/`,
dan client Dart **di-generate** dari file itu, bukan ditulis tangan.

## Quick start

Prasyarat: Docker, [uv](https://docs.astral.sh/uv/), Flutter 3.50.4 atau lebih baru (Dart 3.14; 3.50.0 bisa crash di Android dengan OpenGLES).

```bash
make setup          # deps, backend/.env (secret + JWT key baru), mobile/apps/*/env/dev.json, git hooks
make up             # postgres, redis, mailpit
make migrate
make dev            # API di http://localhost:8000  (docs: /api/v1/docs/, auth spec: /_allauth/openapi.html)
make run            # Flutter app (FLUTTER_ENV=dev|staging|prod)
```

Habis mengubah serializer/view/URL: jalankan `make sync` dan commit `openapi/` + `mobile/packages/...`
bersama perubahan backend. Semua perintah: `make help`.

## Dokumentasi

Semua dokumentasi ada di [docs/](docs/README.md):

- [Getting started](docs/getting-started.md): setup dev lokal, Mailpit, Android, port
- [Struktur proyek](docs/project-structure.md)
- [Kontrak API](docs/api-contract.md): sinkronisasi backend ↔ mobile, aturan kontrak, versioning, client Dart
- [Auth](docs/auth.md): allauth headless + JWT
- [Production](docs/production.md): kesiapan production dan checklist rilis mobile
- [Deployment](docs/deployment.md): deploy backend ke server
