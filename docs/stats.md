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
tanpa endpoint baru, ditambah halaman jurnal digital di HP itu (`recaps.dart`: `recapProvider`,
`recapPrintsProvider`; hari aktif = gabungan keduanya); halaman yang tidak ada datanya dilewati.

## Kilas balik bulan

`month_page.dart` (`/stats/month/{tahun}/{bulan}`): satu halaman berisi hari menulis, karya, halaman
digital, kalender bulan itu dengan hari yang terisi, satu kalimat (`monthInWords`: akhir pekan, hari
berturut-turut, atau hari tersibuk) dan tiga foto terbaru; bisa dibagikan. Halaman planner dihitung,
tapi tidak dipakai sebagai foto; yang isinya hanya himpunan dari planner lain tidak dihitung.

Semua bulan dan tahun ada di **Kilas balik** (`/stats/back`, `recaps_page.dart`), dibuka dari kartu di
My stats: satu tahun sekali tampil, dari yang pertama ada isinya sampai sekarang.

**Tanpa internet**: HP menghitung sendiri dari salinan koleksi dan jurnal digitalnya (`kept_stats.dart`), dengan
aturan yang sama dengan `backend/apps/stats/queries.py`. Keduanya menjumlah hari yang sama di tesnya
(`test_offline_cases.py` dan `kept_rules_test.dart`), jadi yang satu tidak bisa berubah sendirian. `myStatsProvider`
dan `recapProvider` menampilkan dulu hitungan HP, lalu angka server begitu ada; selama masih ada yang belum terkirim,
hitungan HP yang dipakai. Jumlah suka datang dari orang lain: tanpa internet memakai yang terakhir diketahui, dan
tidak ditampilkan bila belum pernah diketahui. Pesan gagal hanya bila di HP tidak ada apa-apa. **Jurnal** (buku
bulanan) masih butuh server.

## Siput yang mengingatkan

Di kepala home (`home/masthead.dart`, `home/reminder.dart`) siput membawa kalender kecil:

| Hari | Balon | Membuka |
|---|---|---|
| 3 hari terakhir bulan | "Januari tinggal 2 hari" | bulan itu |
| tanggal 1–5 | "Januari-mu sudah jadi!" | bulan lalu |
| 29–31 Desember | "2026 tinggal 2 hari" | tahun itu |
| 1–10 Januari | "2026-mu sudah jadi!" | tahun lalu |

Balon menutupi nama app sampai balon atau kalendernya diketuk pertama kali (`recap_seen` di HP itu).
Sesudah itu nama kembali dan kalender diberi titik merah sampai masanya lewat. Tiap pesan dihitung
sendiri. "Sudah jadi" hanya muncul bila ada isinya; "tinggal" tidak untuk yang baru mulai. Animasinya
sekali, dan tidak ada bila HP meminta gerakan dikurangi. Tidak ada notifikasi dari HP.
