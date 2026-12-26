# Statistik (`apps/stats`, `features/stats`)

Dihitung langsung dari data yang ada setiap kali diminta; tidak ada tabel sendiri.

`GET /api/v1/stats/?module=&start=&end=&utc_offset=` — tanpa `start`/`end`: sepanjang waktu.
Kedua hari ikut dihitung. `utc_offset` (menit) menentukan hari dan jam milik siapa.

| Angka | Cara menghitung |
|---|---|
| Waktu | per karya: yang ditulis user (`Item.minutes_spent`, "How long did it take?" di tambah / edit creation), atau kalau kosong yang terukur di sesi live-nya yang sudah berakhir (juga yang dibatalkan). Di live, jeda antara dua kejadian (foto, catatan, bahan dipakai) dihitung paling lama 30 menit, jadi live yang lupa ditutup semalaman tidak jadi 10 jam |
| Uang | pembelian yang ada harganya, pada tanggal belinya (atau tanggal dicatat). Mata uang yang paling sering dipakai jadi yang utama; yang lain disebut terpisah, tidak dikonversi |
| Biaya per karya | nilai bahan yang terpakai (bagian dari harga pembeliannya), dirata-rata per karya yang punya bahan berharga |
| Biaya tiap karya | nilai semua bahan di karya yang selesai dalam rentang itu, kapan pun bahannya dipakai; 10 termahal |
| Favorit | dipakai di karya terbanyak; pemakaian yang ditarik kembali tidak dihitung |
| Hari aktif, minggu berturut-turut, jam, kalender | karya terbit, bahan dipakai, atau mulai live |
| Dibanding sebelumnya (`*_before`) | rentang sama panjang tepat sebelumnya; null untuk sepanjang waktu |
| Belum pernah dipakai | bahan yang masih ada sekarang, tidak tergantung rentang |

**Per bahan / tool**: `GET /api/v1/collection/items/:id/use/` (`?utc_offset=`) — berapa kali dipakai per
bulan, dari pemakaian pertama sampai sekarang (6–24 bulan), kosong kalau belum pernah. Grafiknya di
Overview halaman detail material dan tool.

Kolom grafik per hari (≤ 31 hari), minggu (≤ 120), bulan (≤ 3 tahun), lalu tahun.

**Berbagi** (`stats_share_page.dart`): gambar PNG 1080×1920 (Story) atau 1080×1350 (Post) dibuat di
perangkat dan diserahkan ke menu berbagi milik HP (`share_plus`); browser yang tidak bisa berbagi
mengunduhnya. User memilih warna kertas dan isi gambarnya. **Uang tidak ikut sampai dipilih.**
Tidak ada statistik yang dibuat publik di server.

Belanja per toko dan biaya tiap karya kosong tanpa PRO, setelah PRO dijual ([pro.md](pro.md)).

## Rangkuman akhir tahun

`year_page.dart` (`/stats/year/{tahun}`): tahun itu diceritakan halaman demi halaman (sampul, jumlah
karya, waktu, bahan favorit, bulan tersibuk, penutup), digeser atau diketuk seperti *story*; tiap
halaman bisa dibagikan sebagai gambar 9:16. Datanya dari `GET /stats/` dengan rentang 1 Jan – 31 Des,
tanpa endpoint baru; halaman yang tidak ada datanya dilewati. Pintunya (`YearBanner`, di Home dan My
stats) hanya muncul pada Desember (tahun ini) dan Januari (tahun lalu): `yearToRecap`.
