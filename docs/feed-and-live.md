# Feed, profil

App tab: **Feed · Materials · Tools · Me** (`mobile/lib/src/features/shell/app_shell.dart`,
tiap tab menyimpan tumpukan halaman dan posisi scroll-nya sendiri). Semua foto **persegi 1:1**:
server memotong bagian tengah saat unggah (`apps/core/images.py`).

| Tab | Segmen | Tombol + |
|---|---|---|
| Feed | Latest · Collected; cari `#hashtag` | — |
| Materials | In stock · Used up · Wishlist | material baru (di Wishlist: item `wanted`) |
| Tools | In use · Retired | tool baru |
| Me | Creations · Archive; profil + Edit profile; ⚙︎ Settings | creation baru |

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

## Wishlist

Material/tool berstatus `wanted`: belum dimiliki, tidak bisa dipakai di karya. Mencatat
pembelian ("I bought it") otomatis menjadikannya `active` dan stoknya bertambah.

## Hapus akun

Ikut menghapus profil & avatar, like/collect/hide/report/block.
