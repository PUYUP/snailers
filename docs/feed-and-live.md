# Feed, Live, profil

Tiap hobi adalah app sendiri (lihat [modules.md](modules.md)). Home-nya adalah grid berisi
bagian app: **Feed · Inventory · Live · My creations · Notifications · Account** (`/feed`,
`/inventory`, `/live`, `/me`, ...), masing-masing terbuka penuh dengan tombol Home kembali ke grid.
Feed dan Live hanya menampilkan hobi app itu (`?module=`). Feed › Latest dibaca dari aliran aktivitas
bersama (`/api/v1/activity/`, lihat [modules.md](modules.md#aliran-aktivitas-appsactivity)). Foto memakai **rasio
aslinya**, dikirim API sebagai `aspect_ratio`; hanya avatar yang dipotong persegi
(`apps/core/images.py`).

| Tab | Segmen | Tombol + |
|---|---|---|
| Feed | Latest · Collected; cari `#hashtag` | — |
| Inventory | All · Materials · Tools; Owned · Wishlist · Used up | material/tool baru (All: pilih dulu; di Wishlist: item `wanted`) |
| Live | Now · Recent | Start (atau "Your session" bila sedang live) |
| Me | Creations · Drafts · Archive; profil + Edit profile; ⚙︎ Settings | creation baru |

## Profil publik (`apps/users`)

`Profile`: `@handle` (huruf kecil, 3–30 karakter a-z 0-9 _ ., unik), bio (160), avatar persegi.
Yang tampil ke orang lain: nama, handle, avatar, bio. **Email tidak pernah tampil.**
`GET/PATCH /api/v1/users/me/profile/`, `POST/DELETE /api/v1/users/me/profile/avatar/`.

## Feed (`apps/feed`)

- Isi: creation dengan visibility `public`, sudah terbit (`published_at`), tidak diarsipkan,
  tidak di-*take down*; terbaru dulu. Dikurangi yang disembunyikan/dilaporkan oleh si pembaca,
  dan dari orang yang ia blokir **atau yang memblokirnya**.
- Kartu: foto (70% lebar) di samping daftar bahan & alat (30%): bahan dulu, lalu alat; yang
  privat hanya dihitung ("+2 private"). `sensitive` → foto diburamkan sampai diketuk.
- Interaksi: **like**, **collect** (simpan; segmen Collected), **not interested** (hide),
  **report** (alasan + catatan; ikut menyembunyikan), **block** `@handle` (dua arah).
- Moderasi: admin Django → *Reports* → "Take down the reported creations"
  (`services.take_down`: hilang dari feed & halaman share, tercatat di riwayat; pemilik tetap
  punya itemnya).
- API: `GET /api/v1/feed/` (`?author=`, `?tag=`), `feed/collected/`, `feed/{id}/`,
  `feed/{id}/like|collect/` (POST/DELETE), `feed/{id}/hide|report/`,
  `feed/authors/{handle}/` (+ `block/`), `feed/authors/blocked/`.

## Live (`apps/live`)

Tanpa video: status + progres.

- **Start** (`POST /api/v1/live/`): membuat creation **draft** (belum terbit, tidak di feed)
  + sesi. Satu sesi aktif per orang.
- Selama live: status singkat (`PATCH`), timeline foto/catatan opsional
  (`POST live/{id}/updates/`), dan bahan yang dipakai di creation itu (alur biasa) muncul
  di timeline; bahan privat tampil tanpa nama bagi orang lain.
- **Finish**: sesi berakhir, creation terbit (masuk feed bila public); tanpa foto sendiri,
  foto timeline terakhir jadi cover. **End without publishing**: creation tetap draft
  (Me → Drafts).
- Daftar: `GET /api/v1/live/?state=now|recent` (public saja; recent = 24 jam), `live/mine/`,
  `live/{id}/` (public/unlisted, atau milik sendiri). App menyegarkan sesi tiap 15 detik.

## Wishlist

Material/tool berstatus `wanted`: belum dimiliki, tidak bisa dipakai di karya. Mencatat
pembelian ("I bought it") otomatis menjadikannya `active` dan stoknya bertambah.

## Hapus akun

Ikut menghapus profil & avatar, like/collect/hide/report/block, sesi live & foto timeline.
