# Kontrak API: backend ↔ mobile

## Sinkronisasi

```
 serializer / view berubah
          │  make sync   (atau otomatis: make watch / pre-commit hook)
          ▼
 openapi/api.<versi>.yaml + auth.yaml ──► mobile/packages/snailstamp_api (Dart, typed)
          │                                            │
          ▼                                            ▼
 pytest test_openapi_sync (CI)            swagger_parser --check (CI)
 oasdiff breaking-change check (PR)       flutter analyze → error compile kalau tidak cocok
```

| Situasi | Perintah |
|---|---|
| Habis mengubah serializer/view/URL | `make sync`, lalu commit file `openapi/` + `mobile/packages/...` bersama perubahan backend |
| Sedang aktif mengerjakan API + app | `make watch` (otomatis `make sync` tiap file `.py` disimpan) |
| Cek ujung-ke-ujung terhadap server hidup | `make smoke` (signup → kode via Mailpit → verify → `/me` → refresh) |
| Cek seperti CI | `make check` |

Guard yang sudah terpasang:
- **pre-commit**: menyentuh `backend/**/*.py` menjalankan `make sync`; commit berhenti kalau ada
  file hasil generate yang berubah, jadi spec dan client tidak pernah tertinggal.
- **CI**: `pytest` gagal kalau `openapi/` basi; `swagger_parser --check` gagal kalau client Dart
  basi; `oasdiff` gagal di PR kalau ada **breaking change** pada versi yang sudah ada
  (`api.v*.yaml` maupun `auth.yaml`) atau ada versi yang dihapus.

## Aturan kontrak API (penting untuk skala besar)

App versi lama tetap terpasang di HP user berbulan-bulan, jadi:
1. **Tambah, jangan ubah.** Field atau endpoint baru boleh masuk ke versi yang sedang berjalan.
   Rename/hapus field atau ubah tipe = breaking, jadi harus lewat versi baru (lihat *Versioning* di bawah).
2. **Enum/union toleran.** Client di-generate dengan `unknown_enum_values: preserve`, sehingga nilai
   enum baru dari server tidak membuat app lama crash. Selalu tangani kasus `...Unknown` di `switch`.
3. Spec selalu di-export dengan `config.settings.test` (deterministik), jangan dari `local`.
4. Jangan edit `mobile/packages/snailstamp_api/lib/src/generated/**` dengan tangan.

## Versioning API

Memakai DRF [`NamespaceVersioning`](https://www.django-rest-framework.org/api-guide/versioning/#namespaceversioning):
URL `/api/v1/...` di-mount dengan namespace `v1`, dan DRF mengisi `request.version = "v1"` dari situ.

**Semua REST API ada di folder `api/` milik tiap app**, satu sub-folder per versi:

```
apps/<app>/api/
├── urls.py        VERSIONS = {"v1": "apps.<app>.api.v1.urls", ...}
├── v1/
│   ├── urls.py    URL v1 app ini
│   ├── views.py
│   └── serializers.py
└── v2/            (saat ada breaking change)
```

[backend/config/api_urls.py](../backend/config/api_urls.py) merangkai `api/urls.py` dari setiap app
di `API_APPS` untuk tiap versi di `PUBLISHED`. Infrastruktur bersama (pagination, hook skema) ada
di `apps/core/api/`. Halaman web biasa (mis. halaman share `/s/<id>/`, health check) bukan REST
API dan tetap di luar `api/`.

| | v1 (sekarang) | Menambah v2 |
|---|---|---|
| URL | `/api/v1/` | `/api/v2/` |
| Kode | `apps/<app>/api/v1/` | `apps/<app>/api/v2/` hanya untuk app yang berubah (mulai dari salinan v1) |
| Registry app | `api/urls.py`: `"v1": "apps.<app>.api.v1.urls"` | tambah `"v2"`; app yang tidak berubah menunjuk ke modul v1-nya |
| Registry backend | `PUBLISHED = ("v1",)` | tambah `"v2"` + `ALLOWED_VERSIONS` |
| Spec | `openapi/api.v1.yaml` | `openapi/api.v2.yaml` (otomatis via `make sync`) |
| Client Dart | `package:snailstamp_api/api_v1.dart` → `SnailstampApiV1` | input `api_v2` di `swagger_parser.yaml` + `lib/api_v2.dart` |

- Satu build app memakai satu versi (lihat `snailstampApiProvider`). Versi lama tetap dilayani
  sampai app yang memakainya sudah dipaksa update.
- Perbedaan antarversi bisa berupa modul URL yang berbeda per versi, atau percabangan di view
  dengan `self.request.version` (misalnya di `get_serializer_class`).
- Membuat URL di backend: `rest_framework.reverse.reverse("users:me", request=request)`, yang
  otomatis tetap berada di versi pemanggil.
- Guard: test gagal kalau `VERSIONS` ≠ `ALLOWED_VERSIONS`, kalau ada versi tanpa client Dart,
  atau kalau `api/urls.py` sebuah app mendaftarkan versi yang tidak di-`PUBLISHED`.
  CI gagal kalau sebuah versi dihapus atau mengalami breaking change.

## Memakai client di Flutter

```dart
import 'package:snailstamp_api/api_v1.dart';              // domain API v1
import 'package:snailstamp_api/auth.dart' as auth;        // allauth (pakai prefix: nama bentrok)

final me = await ref.read(snailstampApiProvider).users.usersMeRetrieve();   // -> User
```

Endpoint baru di backend otomatis muncul sebagai method baru di `SnailstampApiV1` setelah `make sync`.
