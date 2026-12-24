# Modul hobi

snailog terdiri dari beberapa **modul**, satu per hobi analog: Journaling, Stop motion,
Spot post (pesan yang hanya bisa dikirim dan dibaca di satu tempat), Bonsai, Fishing, dan
seterusnya. Home menampilkan satu tile per modul; tiap modul punya halaman utama dengan
**tab bar-nya sendiri**. Di bawahnya, semua modul memakai satu sistem yang sama
(inventory, feed, live, nanti notifikasi dan aktivitas), dan setiap data ditandai modulnya.

## Backend (`apps/modules`)

- **Registry di kode** (`registry.py`): `Module` (slug + nama) dan status `available` /
  `coming_soon`. Urutan di sana = urutan di home. Modul baru = rilis (kode di backend dan app),
  bukan pengaturan.
- **Disembunyikan per user**: `HiddenModule(user, module)`. Default semua tampil; datanya
  tetap ada. Ikut terhapus bersama akun.
- **`Item.module`** (default `journaling`, migrasi `collection.0011`): inventory, karya, feed dan
  live session (lewat karyanya) milik satu modul. Item baru hanya bisa dibuat di modul yang
  `available`; bahan dan karya harus dari modul yang sama.
- **Filter `?module=`** (`apps/modules/filters.py`) di `collection/items/`, `items/count/`,
  `tags/`, `feed/` dan `live/`. Tanpa filter: semua modul. Nilai yang tidak dikenal: 400.
  `feed/collected/` dan halaman author tetap lintas modul.

| | |
|---|---|
| `GET /api/v1/modules/` | semua modul (urutan home) + `status` + `hidden` milik saya |
| `PATCH /api/v1/modules/{slug}/` | `{"hidden": true|false}`: sembunyikan / tampilkan lagi |

## App (`mobile/lib/src/features/modules/`)

- **`hobbies.dart`**: tampilan tiap modul (`Hobby`): label, ikon, warna tile, halaman utama
  (`home`, null = belum ada di app) dan nama tab inventory-nya (`inventoryLabel`: Fishing
  memakai **"Tackle"**, yang lain "Inventory"). Server menentukan modul mana yang ada, urutannya
  dan mana yang buka; app menentukan sisanya. Modul yang belum dikenal app dilewati.
- **Home** (`/`, `HobbyHomePage`): grid tile, tanpa tab bar; ⚙︎ ke Settings. Tile `coming_soon`
  bertanda "soon" dan hanya memberi tahu bahwa ia segera hadir.
- **Settings › Hobbies on home** (`/settings/hobbies`): satu switch per modul.
- **Halaman modul**: `AppShell` dibungkus `ModuleScope`. Tab (`ItemsTab`, Feed, Live) membaca
  modulnya dari situ untuk memfilter data, menamai inventory, dan mengisi `module` saat membuat
  item atau memulai live. Tombol ⊞ di header tab (`AllHobbiesButton`) dan tombol back kembali ke home.
- Journaling ada di `/m/journaling/{feed,inventory,live,me}`. Halaman item, feed item, live
  session dan author tetap di rute penuh di atasnya.

## Menambah modul (garis besar)

1. Backend: status `available` di `registry.py`; model/API khusus hobinya di app sendiri bila perlu.
2. App: isi `home` di `hobbies.dart`, lalu rute `/m/<slug>/…` dengan `AppShell` + `ModuleScope`
   dan tab-tabnya (tab bersama seperti inventory cukup dipakai ulang).
3. `make sync`, lalu test.

## Aliran aktivitas (`apps/activity`)

Satu aliran untuk semua hobi, seperti activity di BuddyPress. Feed tiap modul adalah aliran
ini yang difilter ke modulnya.

- **`Activity`**: `actor`, `module`, `type`, `item` (selalu ada: karya, pohon, tangkapan…),
  `live_session` (opsional), `payload`, `occurred_at`.
- **Jenis sekarang**: `published` (karya terbit), `went_live` (mulai live), `finished_live`
  (live selesai **dan** karyanya terbit: satu aktivitas, bukan dua). Live yang dibatalkan hanya
  menyisakan `went_live`.
- **Ditulis oleh service modul** lewat `activity.record(...)`, dalam transaksi perubahannya:
  `collection.create_item` / `collection.publish` (`announce=False` bila pemanggil mencatat
  aktivitasnya sendiri) dan `live.start` / `live.finish`. Modul baru menambah jenisnya di
  `Activity.Type` lalu memanggil `record`.
- **Siapa yang melihat tidak disalin**: dibaca dari item saat aliran dibaca (`queries.stream`):
  public, tidak diarsipkan/di-takedown, bukan dari/ke orang yang diblokir, bukan item yang
  disembunyikan; karya harus sudah terbit, kecuali `went_live`. Item jadi private = semua
  aktivitasnya hilang dari feed.
- `GET /api/v1/activity/?module=&author=`: terbaru dulu, cursor. Tiap entri membawa `creation`
  (kartu feed lengkap; `published_at` null selama masih dibuat live) dan data live datar
  (`live_session_id`, `is_live`, `live_status`, `live_cover`).
- Migrasi `activity.0002` mengisi aliran dari data lama.
- App: tab Feed › Latest = `ActivityList` (`feed/presentation/activity_list.dart`): `published`
  memakai `FeedCard`, `finished_live` sama dengan tautan "Made live", `went_live` memakai
  `LiveActivityCard`; jenis yang belum dikenal app dilewati. Collected dan pencarian #hashtag
  tetap daftar karya (`/feed/`).

## Berikutnya

- **Notifikasi** bersama, bertanda modul.
- Komentar pada aktivitas.
- Ikon tile digambar sendiri (sekarang ikon Material).
