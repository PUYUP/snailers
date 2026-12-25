# Getting started

Prasyarat: Docker, [uv](https://docs.astral.sh/uv/), Flutter 3.50.4 atau lebih baru (Dart 3.14; 3.50.0 bisa crash di Android dengan OpenGLES).

```bash
make setup          # deps, backend/.env (secret + JWT key baru), mobile/apps/*/env/dev.json, git hooks
make up             # postgres, redis, mailpit
make migrate
make dev            # API di http://localhost:8000  (docs: /api/v1/docs/, auth spec: /_allauth/openapi.html)
make run            # Flutter app (FLUTTER_ENV=dev|staging|prod)
```

- Email (kode verifikasi, reset password) di dev masuk ke Mailpit: http://localhost:8025
- **Android**: jalankan `make android-reverse` sekali per device/emulator, maka `localhost:8000`
  dari device mengarah ke laptop. HTTP polos hanya diizinkan di build debug.
- Port bentrok dengan service lokal? Override di `.env` root, misalnya `REDIS_PORT=6380`, lalu
  samakan `REDIS_URL` di `backend/.env`.

Semua perintah lain: `make help`. Setelah mengubah API, baca [api-contract.md](api-contract.md).
