# Struktur proyek

Monorepo untuk **snailog**: REST API (Django 6.1 + DRF + django-allauth headless, PostgreSQL)
dan aplikasi mobile (Flutter 3.50). Kontrak antara keduanya adalah file OpenAPI di `openapi/`,
dan client Dart **di-generate** dari file itu, bukan ditulis tangan.

```
.
├── backend/                     Django project (uv, Python 3.14)
│   ├── config/settings/         base · local · test · production
│   ├── apps/core/               base models, health, email via Celery, media, export spec;
│   │                            api/: pagination + hook skema bersama
│   ├── apps/users/              custom User (email-only, UUIDv7); api/v1/: /api/v1/users/...
│   ├── apps/collection/         koleksi: item, stok, pemakaian, ledger (docs/collection.md);
│   │                            api/v1/: /api/v1/collection/... + /api/v1/public/...
│   ├── apps/feed/               feed karya publik, like/collect, hide/report, block (docs/feed-and-live.md)
│   ├── apps/live/               sesi live: draft creation, status, timeline, finish (docs/feed-and-live.md)
│   ├── apps/journal/            jurnal digital: buku, halaman, tiap benda di halaman (docs/journal-canvas.md)
│   │   (setiap app: REST API di api/<versi>/, didaftarkan di api/urls.py; lihat api-contract.md)
│   ├── deploy/                  ← SATU-SATUNYA yang dikirim ke server (compose, Caddy, deploy.sh)
│   └── tests/
├── openapi/                     ← KONTRAK (di-generate, di-commit, di-review di PR)
│   ├── api.v1.yaml              domain API per versi (drf-spectacular; nanti api.v2.yaml, ...)
│   └── auth.yaml                auth flows  (django-allauth headless, app client + JWT)
├── mobile/                      Flutter workspace: satu app per hobi (Riverpod, go_router, Dio)
│   ├── packages/snailog_api/    client Dart hasil generate (swagger_parser, tanpa build_runner)
│   ├── packages/snailog_core/   semua yang dipakai bersama oleh app-app hobi
│   └── apps/journal/            snailog journal (env/*.example.json: config per environment)
├── docs/                        dokumentasi (kamu di sini)
├── docker-compose.yml           infrastruktur DEV saja (postgres, redis, mailpit); tidak pernah di-deploy
├── Makefile                     semua perintah: `make help`
└── .github/workflows/           ci.yml · backend-checks.yml (reusable) · deploy-backend.yml
```

Lihat juga: [api-contract.md](api-contract.md) untuk alur `openapi/` → client Dart, dan
[deployment.md](deployment.md) untuk isi `backend/deploy/`.

## Bahasa

English, Indonesia, Melayu, Jepang, Korea, Mandarin tradisional, Thai, Jerman, Prancis, Spanyol,
Portugis (Brasil), Italia dan Polandia. Bawaannya bahasa ponsel bila termasuk di sini, selain itu
English. Orang memilih di pembuka (`features/welcome`) dan bisa menggantinya di Account › Appearance
› Language; pilihan disimpan di perangkat (`language`). Semua terjemahan selain Indonesia ditulis
mesin dan belum dibaca penutur aslinya.

- **App:** tulis teks dalam bahasa Inggris di tempatnya, `tr('{count} left', {'count': 3})`, lalu
  tambahkan padanannya di setiap `lib/src/i18n/<bahasa>.dart`. `test/i18n_test.dart` menyebut yang
  tertinggal. Label di konstanta disimpan sebagai `_label` dengan getter `label => tr(_label)`; jangan
  menyimpan hasil `tr` di `static final`, karena tidak ikut berganti. Label di tengah kalimat lewat
  `small()` (Jerman tetap berhuruf besar); nama bulan dan hari, juga yang pendek, dari
  `i18n/dates.dart`, jangan dipotong sendiri.
- **Server:** app mengirim `Accept-Language`; `AppLanguageMiddleware` memakainya untuk `/api/` dan
  `/_allauth/`. Teks dibungkus `gettext`, terjemahannya di `backend/locale/<bahasa>/LC_MESSAGES/django.po`;
  setelah mengubahnya jalankan `make messages`. Push memakai bahasa tiap perangkat
  (`Device.language`).
- **Bahasa baru:** satu nilai di `AppLanguage` dan `textsOf` (`i18n/tr.dart`) dengan daftarnya,
  `LANGUAGES` di `config/settings/base.py`, dan satu folder di `backend/locale/`. Pemisah ribuan di
  `labels.dart`, bahasa suara di `speech_input.dart`.
- **Istilah Indonesia:** Materials = Bahan, Tools = Alat, Creations = Karya, drawer = laci. Live, Feed dan
  washi tetap. Sapaan "kamu".

## Tampilan terang dan gelap

Tema ada di `snailog_core/lib/src/theme/`. Pilihannya (Automatic, Light, Dark) di halaman Account,
disimpan di perangkat (`theme_mode.dart`, `preferencesProvider`) dan dibaca sebelum frame pertama
oleh `runSnailog`. Kertas berwarna pastel tetap terang di tema gelap, sedikit diredupkan dengan
`AppTheme.lit`, dan isinya dibungkus `Theme(data: AppTheme.light())` supaya tulisannya tetap gelap.
