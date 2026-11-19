# Koleksi (Collection)

Backend: `backend/apps/collection/`. Semua penulisan data lewat `services.py`, yang menulis
perubahan, pergerakan stok, dan catatan ledger dalam **satu transaksi**.

## Model

```
Item  kind: consumable | durable | creation
      status: active | used_up | broken | lost
      visibility: private | unlisted | public  (+ shared_acquisition_fields)
 ├─< ItemPart        isi per satuan (lembar stiker: Kucing ×1, Anjing ×2); minimal 1 part
 ├─< Lot             satu pembelian: tanggal, tempat, harga + mata uang, alasan, jumlah
 ├─< StockMovement   ledger stok per (part, lot); ItemPart.quantity = cache jumlahnya
 ├─< ItemPhoto       banyak foto, berurutan
 ├─< tags            hashtag (django-taggit, lewat core.UUIDTaggedItem)
 └─< ItemEvent       riwayat semua perubahan item
Usage                bahan (item/part, qty) dipakai di karya; UsageReversal membatalkannya
```

- **Consumable** (stiker, washi): punya stok. **Durable** (pena, lem): tanpa stok; jumlah
  pemakaian = jumlah `Usage`, dan statusnya diubah manual (habis/rusak/hilang).
  **Creation** (halaman jurnal): dibuat dari bahan, punya stok 1, dan bisa dipakai lagi
  sebagai bahan karya lain (halaman → buku).
- **Pelacakan stiker satuan:** stok dicatat per *desain* (part) dan per *pembelian* (lot).
  Stiker yang identik tidak dibedakan satu per satu; setiap `Usage` adalah jejak stiker
  yang dipakai, termasuk dari pembelian mana (`Usage.lots`). Stiker unik (edisi terbatas)
  dijadikan item sendiri.
- Part ditentukan saat item dibuat (hanya consumable). Item tanpa rincian punya satu part
  default (nama kosong) = item itu sendiri.

## Aturan

- **Pemakaian** mengambil stok dari pembelian terlama dulu (FIFO). Stok tidak boleh minus
  (mode online). Karya tidak boleh dibuat dari dirinya sendiri, langsung maupun berantai.
  Bahan berstatus selain `active` tidak bisa dipakai.
- **Pembatalan** (`POST /usages/{id}/reverse/`) mengembalikan stok ke pembelian asalnya.
  Catatan pemakaian aslinya tetap ada; satu pemakaian hanya bisa dibatalkan sekali.
- **Koreksi stok / hilang** (`POST /items/{id}/adjustments/`): pengurangan juga FIFO.
- **Jumlah unit pembelian tidak bisa diubah**; koreksi lewat adjustment. Detail lain
  (harga, tempat, alasan) bisa, dan perubahannya tercatat.
- **Ledger tidak bisa diubah/dihapus:** trigger PostgreSQL (migrasi `0003`) menolak setiap
  UPDATE/DELETE pada `ItemEvent`, `StockMovement`, `Usage`, `UsageReversal`, termasuk dari
  admin atau shell. Item tidak dihapus, hanya diarsipkan (`archived`). Admin Django hanya baca.
- Semua data milik user; objek user lain dijawab 404.

## Privasi (belum ada endpoint publik)

`visibility` dan `shared_acquisition_fields` (price/place/date/reason; default tidak ada)
sudah disimpan. Saat endpoint publik dibuat: data pembelian hanya tampil untuk field yang
dipilih pemilik, dan bahan yang privat di karya publik **disembunyikan**.

## Siap-offline (tahap berikutnya)

Create menerima `id` (UUIDv7 dari HP) dan `occurred_at` (jam HP); ledger juga menyimpan
`recorded_at` (jam server). Rencana untuk mode offline: HP mengirim kejadian, bukan angka
stok; stok boleh sementara minus dan ditandai untuk diperbaiki user; nomor urut server
untuk menarik perubahan; foto diunggah dari antrean.

## API (`/api/v1/collection/`)

| | |
|---|---|
| `items/` | GET daftar (`?kind=`, `status`, `visibility`, `tag`, `q`, `archived`), POST tambah |
| `items/{id}/` | GET detail (part + stok, pembelian, foto, `times_used`), PATCH ubah |
| `items/{id}/lots/` | GET pembelian, POST catat pembelian (stok bertambah) |
| `items/{id}/adjustments/` | POST koreksi stok / hilang |
| `items/{id}/photos/` | POST unggah foto (multipart) |
| `items/{id}/history/` | GET riwayat item, terbaru dulu |
| `items/{id}/used-in/` · `materials/` | GET dipakai di mana · dibuat dari apa |
| `lots/{id}/` | PATCH detail pembelian |
| `photos/{id}/` | PATCH caption/urutan, DELETE hapus (tercatat) |
| `usages/` · `usages/{id}/reverse/` | POST pakai bahan · POST batalkan |
| `tags/` | GET hashtag milik user + jumlah item |

## App (Flutter)

`mobile/lib/src/features/collection/`: halaman utama setelah login adalah koleksi.

| Layar | Rute | Isi |
|---|---|---|
| Koleksi | `/` | grid item, filter jenis (Materials/Tools/Creations) + hashtag, cari, tombol + |
| Tambah / ubah item | `/items/new?kind=`, `/items/:id/edit` | jenis, nama, catatan, satuan, hashtag, desain per satuan, pembelian pertama; saat ubah: status + arsip |
| Detail | `/items/:id` | foto (tambah dari kamera/galeri, tekan lama untuk hapus), stok per desain + koreksi, "Made with" / "Used in" (bisa *take back*), pembelian |
| Tambah bahan ke karya | `/items/:id/use` | pilih bahan yang masih ada stok/aktif, desain, jumlah |
| Riwayat | `/items/:id/history` | ledger item sebagai kalimat, dikelompokkan per hari |

Semua tulis lewat `CollectionActions` (`collection_providers.dart`), yang menyegarkan layar
terkait setelah berhasil. Teks untuk enum dan riwayat ada di `labels.dart`; nilai baru
dari server yang belum dikenal app tampil apa adanya, tidak crash.

**Kontrak API untuk client:** objek bersarang yang bisa `null` tidak dipakai di respons,
karena client Dart hasil generate tidak bisa mem-parse `null` di sana. Hook skema
(`apps/core/schema.py`) menggagalkan `make schema` kalau ada; pakai field skalar nullable
(contoh: `Usage.reversed_at` + `reversal_note`, bukan objek `reversal`).
