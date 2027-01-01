# Production

**Cara deploy backend: lihat [deployment.md](deployment.md).** Ringkasnya, di server:
`git pull && ./deploy.sh build` (di `backend/deploy`). Docker mem-build image di server itu,
menjalankan migrasi, lalu mengganti servisnya. `./deploy.sh check` mencoba semua layanan.

Image: `backend/Dockerfile` (multi-stage, non-root, gunicorn gthread, static via whitenoise).
`DJANGO_SETTINGS_MODULE=config.settings.production` adalah default di image.

| Topik | Yang sudah ada | Yang perlu disiapkan saat deploy |
|---|---|---|
| Secrets | Semua dari env var; production menolak start tanpa `DJANGO_ALLOWED_HOSTS` | `DJANGO_SECRET_KEY`, `JWT_PRIVATE_KEY` (`make jwt-key`) dari secret manager |
| Database | `CONN_MAX_AGE` + health checks, opsi `DB_POOL`, `DB_PGBOUNCER=true` untuk PgBouncer transaction mode | PgBouncer di depan Postgres saat replika API banyak |
| Migrasi | `deploy.sh` menjalankan `migrate` sekali sebelum rollout | Migrasi harus backward compatible (expand → contract) |
| Probes | `/healthz` (liveness), `/readyz` (DB + cache); dijawab sebelum validasi `ALLOWED_HOSTS` dan redirect HTTPS | — |
| Async | Celery (acks_late, prefetch 1); email production selalu lewat Celery dengan retry | Jalankan service `worker` (+ `beat` bila ada jadwal) |
| Keamanan | HSTS, SSL redirect, secure cookies, admin di `DJANGO_ADMIN_URL` | TLS di load balancer yang meneruskan `X-Forwarded-Proto` |
| Observability | Log JSON satu baris per event, Sentry: server (`SENTRY_DSN` di `.env`) dan app (`SENTRY_DSN` di `env/prod.json`, `core/error_reports.dart`; tanpa nama, email, isi atau gambar layar) | Agregator log; atur sample rate tracing |
| Rate limit | DRF throttle (anon/user, di Redis) + rate limit allauth | Sesuaikan `THROTTLE_*` |
| Media upload | Foto langsung dari HP ke storage, tanpa metadata, nama acak, hanya lewat URL bertanda tangan; S3-compatible via `MEDIA_S3_*` | Buat bucket **privat** di R2 + kunci akses, CORS dan lifecycle ([deployment.md](deployment.md#photos-cloudflare-r2)), isi `MEDIA_S3_*` |
| Berbagi | `snailog.com/journal/p/<id>` (item) dan `/journal/@handle` (orang): `site/worker.js` mengambilnya dari server (`/s/<id>/`, `/u/journal/<handle>/`; link lama `/s/…` tetap hidup). Di HP dengan app, link membuka app (`site/static/.well-known/assetlinks.json` berisi SHA-256 kunci Play dan kunci upload; `AndroidManifest.xml`; `features/shared_links`) | `SITE_URL` dan `ON_GOOGLE_PLAY` di `.env`; app hobi baru: tambah entri di `assetlinks.json` dan `android` di `apps/modules/registry.py` |
| Halaman profil | `snailog.com/journal/@handle`, diteruskan `site/worker.js` ke `/u/journal/<handle>/` | Set `SITE_URL=https://snailog.com` |
| Backup | Database tiap 6 jam ke bucket sendiri, `./deploy.sh restore` mengembalikannya, juga cadangan dari sebelum rilis yang menambah tabel | `BACKUP_S3_BUCKET` + lifecycle 30 hari; coba restore ke database sampingan ([deployment.md](deployment.md#backups)) |
| Tugas terjadwal | Celery beat: stok, backup, pengingat, sesi lama, langganan (`CELERY_BEAT_SCHEDULE` di `config/settings/base.py`) | Jalankan tepat satu service `beat` |

## Setiap kali membangun versi rilis

Buka APK rilisnya (`flutter build apk --release`) di perangkat virtual sebelum dipasang atau diunggah, terutama setelah paket
Android atau plugin ditambah atau dinaikkan. R8 hanya bekerja di versi rilis: tes dan versi debug bisa lulus sementara
versi rilisnya berhenti begitu dibuka. Itu terjadi di 1.3.0 (15) karena pembaca tulisan tangan; aturannya ada di
`mobile/apps/journal/android/app/proguard-rules.pro`.

## Sebelum rilis pertama mobile

- Kebijakan privasi `/privacy/` dan aturan `/terms/` (`backend/apps/core/legal.py`, `templates/legal/`)
  dilayani backend dan ditautkan dari app. Isi `LEGAL_OPERATOR` dan `SUPPORT_EMAIL`, minta seseorang
  yang paham hukum membacanya, dan pakai alamatnya di App Store / Google Play (hapus akun:
  `/privacy/#delete`).
- Ikon app dibuat oleh `mobile/apps/journal/tool/app_icon.py` (siput yang sama dengan `ui/snail.dart`).
- Tiap app hobi punya bundle/application ID sendiri (`com.snailog.journal`, nanti
  `com.snailog.catch`, ...). Pastikan sebelum terbit, karena setelah ada di store ID tidak bisa diubah.
- App dulu bernama snailstamp. Nama database, `/opt/snailstamp`, image `snailstamp-api` dan nama
  proyek compose sengaja dibiarkan supaya data dan server yang sudah ada tetap terhubung.
- Isi `mobile/apps/<hobi>/env/staging.json` dan `prod.json` (salin dari `*.example.json`) dengan URL HTTPS asli.
