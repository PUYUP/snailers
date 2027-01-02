# Koleksi (Collection)

Backend: `backend/apps/collection/` (REST API di `api/v1/`, halaman share di `views.py`, aturan
berbagi di `sharing.py`). Semua penulisan data lewat `services.py`, yang menulis
perubahan, pergerakan stok, dan catatan ledger dalam **satu transaksi**.

## Model

```
Item  module: journaling | fishing | …  (lihat modules.md)
      kind: consumable | durable | creation
      status: active | used_up | broken | lost
      visibility: private | selected | followers | unlisted | public  (+ shared_acquisition_fields)
 ├─< ItemPart        isi per satuan (lembar stiker: Kucing ×1, Anjing ×2); minimal 1 part
 ├─< Lot             satu pembelian: tanggal, tempat, harga + mata uang, alasan, jumlah
 ├─< StockMovement   ledger stok per (part, lot); ItemPart.quantity = cache jumlahnya
 ├─< ItemPhoto       banyak foto, berurutan
 ├─< tags            hashtag (django-taggit, lewat core.UUIDTaggedItem)
 └─< ItemEvent       riwayat semua perubahan item
Usage                bahan (item/part, qty) dipakai di karya; UsageReversal membatalkannya
```

- Status `wanted` = wishlist (belum dimiliki); mencatat pembelian ("I bought it") menjadikannya
  `active`. Hanya material/tool yang belum pernah dibeli yang bisa dijadikan `wanted`; karya tidak
  pernah. Foto disimpan dengan **rasio aslinya** (`apps/core/uploads.py`); API mengirim `aspect_ratio`.
- **Hampir habis:** `days_left` (daftar & detail; `queries.running_low`) = sisa stok ÷ laju pakai 90
  hari terakhir, hanya bila perkiraannya ≤ 45 hari dan sudah dipakai ≥ 2 kali; pemakaian dianggap
  tersebar minimal 30 hari supaya satu hari sibuk tidak menipu. `?low=true` menyaringnya; di app:
  strip **Running low** di atas daftar material.
- **Beli lagi:** `buy_again` menaruh item yang masih dimiliki (atau sudah habis) di wishlist tanpa
  mengubah statusnya; mencatat pembelian menghapus tandanya. `?wishlist=true` = `wanted` atau
  `buy_again`.
- **Consumable** (stiker, washi): punya stok, dan **statusnya mengikuti stok**: begitu unit
  terakhir (semua desain) habis, otomatis `used_up`; stok yang bertambah lagi (pembelian,
  pembatalan pemakaian, koreksi +) otomatis mengembalikannya ke `active`. Mengambil stok dari
  item yang ditandai habis secara manual tidak menghidupkannya lagi, dan `broken`/`lost`/`wanted`
  tidak pernah diubah otomatis. Perubahan otomatis tercatat di riwayat (`"automatic": true`;
  app: "All used up" / "Back in stock"). **Durable** (pena, lem): tanpa stok; jumlah
  pemakaian = jumlah `Usage`, dan statusnya diubah manual (habis/rusak/hilang).
  **Creation** (halaman jurnal): dibuat dari bahan, punya stok 1, dan bisa dipakai lagi
  sebagai bahan karya lain (halaman → buku).
- **Pelacakan stiker satuan:** stok dicatat per *desain* (part) dan per *pembelian* (lot).
  Stiker yang identik tidak dibedakan satu per satu; setiap `Usage` adalah jejak stiker
  yang dipakai, termasuk dari pembelian mana (`Usage.lots`). Stiker unik (edisi terbatas)
  dijadikan item sendiri.
- Item tanpa rincian punya satu part default (nama kosong) = item itu sendiri. Desain bisa
  ditambah belakangan (`POST items/{id}/parts/`): pembelian yang sudah ada ikut mendapat
  unitnya (setiap lembar yang dibeli memuat desain itu). Item yang dihitung utuh hanya bisa
  dipecah menjadi desain selama belum punya riwayat stok. Nama desain bisa diganti.

## Aturan

- **Karya baru beserta bahannya:** `POST items/` dengan `kind: creation` boleh membawa
  `materials` ([{material, part?, quantity?}]); karya dan semua pemakaiannya disimpan dalam
  satu transaksi, dibaca dan ditulis sekaligus (`_Table` di `services.py`): 30 bahan sama banyak query-nya
  dengan satu. Satu bahan gagal (mis. stok kurang) = tidak ada yang tersimpan, dan
  errornya menyebut bahan mana (`"Kucing & Kawan: Only 5 left…"`).
- **Pemakaian** mengambil stok dari pembelian terlama dulu (FIFO); pembelian tanpa tanggal
  dihitung dari tanggal dicatat. Stok tidak pernah minus; yang terjadi tanpa koneksi lihat
  [Tanpa internet](#tanpa-internet). Karya tidak boleh dibuat dari dirinya sendiri, langsung maupun berantai.
  Bahan berstatus selain `active` tidak bisa dipakai.
- **Pembatalan** (`POST /usages/{id}/reverse/`) mengembalikan stok ke pembelian asalnya.
  Catatan pemakaian aslinya tetap ada; satu pemakaian hanya bisa dibatalkan sekali.
- **Koreksi stok / hilang** (`POST /items/{id}/adjustments/`): pengurangan juga FIFO. Stok
  karya tidak bisa dikoreksi (selalu tepat 1 sampai dipakai di karya lain).
- **Urutan kunci:** item dulu, baru part-nya, di semua fungsi yang mengubah stok (mencegah deadlock).
- **Jumlah unit pembelian tidak bisa diubah**; koreksi lewat adjustment. Detail lain
  (harga, tempat, alasan) bisa, dan perubahannya tercatat.
- **Ledger tidak bisa diubah/dihapus:** trigger PostgreSQL (migrasi `0003`) menolak setiap
  UPDATE/DELETE pada `ItemEvent`, `StockMovement`, `Usage`, `UsageReversal`, termasuk dari
  admin atau shell. Item tidak dihapus, hanya diarsipkan (`archived`). Admin Django hanya baca.
  **Satu-satunya pengecualian: hapus akun** (lihat di bawah).
- Semua data milik user; objek user lain dijawab 404.
- **Cek stok:** `ItemPart.quantity` adalah cache dari ledger. `manage.py check_stock [--fix]`
  membandingkan keduanya; Celery beat menjalankannya tiap hari 03:17 dan memperbaiki cache
  sambil mencatat error (selisih berarti ada yang menulis ke DB di luar `services`). Perbaikan
  membaca ulang ledger sambil mengunci part, jadi tidak menimpa stok yang baru saja berubah.

## Foto

- Foto **langsung dari HP ke storage**, tidak lewat server kita (`apps/core/uploads.py`,
  `photo_upload.dart`):
  1. HP mengolahnya: ditegakkan, maks 2400 px + thumbnail 640 px, JPEG **tanpa metadata**
     (lokasi GPS tidak pernah meninggalkan HP).
  2. `POST /api/v1/uploads/` dengan ukuran kedua file → alamat PUT untuk masing-masing (15 menit,
     terikat ukuran dan tipenya) dan token `photo` (24 jam, sekali pakai).
  3. HP mem-PUT keduanya ke `incoming/`, lalu menyebut token itu di endpoint yang memakainya
     (foto item, live, avatar). Server membaca 64 KB pertama saja (JPEG, tanpa metadata, ukuran
     pas), lalu storage memindahkannya ke tempat tetapnya.
  Lokal tanpa bucket, server dev sendiri yang menerima PUT-nya. Nama file acak.
- File **tidak pernah publik**: hanya bisa diakses lewat URL bertanda tangan yang kedaluwarsa
  (berlaku sampai akhir jendela 6 jam berikutnya). Tokennya tidak memuat waktu penandatanganan,
  jadi URL-nya **identik selama jendela itu** dan app bisa men-cache gambar per URL.
  Foto koleksi sendiri: `/media/<token>/` (`signed_url` di `apps/core/media.py`), pendek karena ikut disimpan
  di HP. Lokal: view itu menyajikan filenya. Produksi: set `MEDIA_S3_*` (S3, R2, MinIO), bucket privat;
  view itu me-redirect ke URL presigned storage.
  Foto yang dilihat banyak orang (feed, komentar, foto profil, live, kilas balik): `shown_url`, **langsung ke
  storage** tanpa mampir ke server. Tanda tangannya memakai waktu awal jendela, bukan waktu sekarang, jadi
  tetap identik selama jendela itu.
- Di belakang `#` ada nama fotonya, yang tidak pernah berubah: dengan itu app menyimpan foto di HP. Foto dari luar
  koleksi sendiri diberi `+` di depan.
- Grid memakai thumbnail; ganti caption, jadikan cover (urutan 0), hapus (file ikut dihapus).

## Berbagi (privasi)

**Privat sejak awal**, tanpa kecuali: karya, bahan, alat, halaman digital, planner, dan sejak 1.3.0 juga live. Jenis
jurnal baru mengikuti aturan yang sama, dan app mengatakannya di tempat memilih (`VisibilityPicker`, `_askSight`) dan
di halaman terakhir cerita pembuka.

| `visibility` | Siapa bisa lihat |
|---|---|
| `private` (default) | hanya pemilik; tidak ada `share_url` |
| `selected` | orang pilihan, dan yang diizinkan masuk; untuk jurnal fisik dan halaman digital, tidak untuk bahan dan alat ([people.md](people.md)) |
| `followers` | semua pengikut; sama |
| `unlisted` | siapa saja yang punya link; halaman `noindex` |
| `public` | siapa saja |

- Item yang dibagikan punya `share_url` → halaman web `snailog.com/journal/p/<id>` (di server `/s/<id>/`); JSON di
  `GET /api/v1/public/items/{id}/` (tanpa login). Item yang diarsipkan berhenti dibagikan.
- Data pembelian hanya tampil untuk field yang dipilih pemilik (`shared_acquisition_fields`:
  price, place, date, reason); default tidak ada yang tampil.
- Di karya yang dibagikan, **bahan yang privat disembunyikan** dan hanya dihitung
  ("and 2 private materials"), karena bisa saja berisi hal yang tak ingin ditunjukkan.

### Drawer

Bahan dan alat yang `public` ada di **drawer** pemiliknya (tab di halaman author, `feed-and-live.md`).

- `Item.shown_at`: kapan masuk drawer (urutannya); `favorite` 1–4: saku favorit; `wished_from`:
  item orang lain yang membuatku menaruhnya di wishlist.
- `POST items/drawer/` (`add`, `remove`, `favorites`) mengatur banyak item sekaligus
  (`services.arrange_drawer`). App: strip di Materials dan Tools → `/drawer/pick`.
- Yang baru ditunjukkan jadi satu aktivitas `showed` per 24 jam, bukan satu per item.
- Orang lain melihat foto, nama, catatan, hashtag, berapa kali dipakai dan karya publik yang
  memakainya. Tidak pernah harga, toko, atau sisa stok.

## Hapus akun

`POST /api/v1/users/me/delete/` dengan password: menghapus seluruh koleksi, termasuk
ledger dan file foto, lalu akunnya. Trigger ledger mengizinkan DELETE hanya bila transaksi
menyetel `collection.erasing = 'on'` (`SET LOCAL`, migrasi `0005`), dan itu hanya dilakukan
`services.erase_owner_data`. UPDATE tetap selalu ditolak.

## Unduh data

**Account → Download my data** membuat satu ZIP di HP (`features/export/`), gratis untuk semua; juga
ditawarkan di dialog hapus akun.

- `GET /api/v1/export/?after=` (`apps/export`) memberi datanya 100 baris sekali minta, tabel demi tabel:
  profil, bahan, desain, pembelian, karya, yang dipakai, stok, live, momen live, yang dikoleksi, disukai, dan
  diikuti, hashtag, foto. `next` dipakai sebagai `after` berikutnya. Tidak ada tugas di server dan tidak ada
  berkas yang menunggu: foto datang dari storage langsung ke HP.
- Isinya: `*.csv` (dengan BOM, supaya dibuka Excel dengan benar; judul dan nilainya dalam bahasa app),
  `photos/`, `journals/<buku>/000.jpg…` (halaman jurnal digital digambar di HP), `made/` (stiker, stempel dan
  kertas buatan sendiri), dan `README.txt`.
- Ditulis langsung ke berkas (`zip.dart`, tanpa kompresi, ZIP64), jadi ribuan foto tidak memenuhi memori.
  Koneksi putus: tombol Continue melanjutkan dari tempat berhentinya. Foto yang tidak ada lagi disebut di akhir.
- Kolom baru di server muncul apa adanya sampai app punya kata untuknya (`sheets.dart`).

## Tanpa internet

Di toko tanpa sinyal atau di pesawat, koleksi tetap jalan: lihat, cari, saring, riwayat dan grafik; tambah,
ubah, beli, pakai, batalkan, koreksi stok, dan foto. Semua yang dilakukan dikirim begitu ada koneksi lagi. Beranda
tampil seperti terakhir kali, dengan jumlah dan foto dari salinan. Yang bukan koleksi (suka, komentar, ikuti, profil,
live yang sudah berjalan, notifikasi, laci) ikut antrean yang sama: [Selain koleksi](#selain-koleksi). Jurnal digital
punya caranya sendiri ([journal-canvas.md](journal-canvas.md)), begitu juga foto dan catatan selama live
([feed-and-live.md](feed-and-live.md)). Pita dan halamannya menghitung semuanya bersama. Di web tidak ada salinan.

**Prinsipnya:** selama ada koneksi, server yang menjawab, dan salinan di HP mengikuti. Begitu koneksi hilang (atau
8 detik tanpa jawaban), salinan yang menjawab dengan **aturan yang sama** dengan server. HP menyimpan *kejadian*, bukan
angka stok; kejadian itu diterapkan di atas salinan, dan nanti diceritakan ke server satu per satu sesuai urutannya.
Selama masih ada yang belum diceritakan, salinan tetap yang menjawab, karena server belum tahu semuanya.
Sinyal satu garis dianggap sama: kalau jawabannya datang lebih lambat dari 8 detik, yang menunggu tetap terkirim, tapi
halaman tetap dijawab salinan sampai koneksinya cukup cepat lagi.

### Server

- **Salinan:** `GET copy/` (`copies.py`). Pertama semuanya, per bagian (item, lalu pemakaian, lalu kejadian); setelah itu
  hanya yang berubah. App memanggilnya lagi dengan `next` dari jawaban sebelumnya. Bagian baru mulai 2 menit
  sebelum tempat terakhir: diterima dua kali tidak apa-apa, terlewat iya.
- **ID dari HP:** item, desain, pembelian, pemakaian, foto dan koreksi boleh membawa `id`. ID yang sudah ada dijawab 409,
  dan app menganggapnya sudah terkirim. Bersama header `Idempotency-Key`, satu perubahan tidak pernah tercatat dua kali.
- **`late: true`** untuk yang terjadi tanpa koneksi. Itu sudah terjadi, apa pun hitungan server sekarang:
  - bahan yang dipakai lebih banyak dari stoknya **tidak ditolak**; kekurangannya ditutup koreksi otomatis di riwayat
    (`stock_adjusted` dengan `automatic: true`), dan stok tetap tidak pernah minus. Contoh: dua HP sama-sama memakai
    lembar terakhir;
  - yang hilang tidak bisa lebih banyak dari yang ada;
  - field yang sudah diubah lagi di tempat lain sesudahnya dibiarkan: yang lebih baru yang menang, per field.
- **Nama tetap untuk foto:** URL foto berganti tiap beberapa jam, tapi di belakang `#` ada nama filenya, yang tidak pernah
  berubah. Dengan itu HP tahu foto mana yang sudah dimilikinya. `GET photos/?ids=` memberi alamat baru.

### App (`features/kept/`)

| File | Isi |
|---|---|
| `kept_rules.dart` | aturan server di HP: menjawab daftar, detail, riwayat, dan menerapkan perubahan |
| `kept_collection.dart` | kapan server dan kapan salinan yang menjawab, antrean, pengiriman, foto kecil |
| `kept_store.dart`, `kept_files.dart` | yang disimpan di HP, per akun: baris JSON yang hanya ditambah di belakang, aman kalau app mati di tengah menulis |
| `kept_pictures.dart`, `picture_files.dart` | foto di HP: yang kecil maks. 250 MB, yang besar 120 MB; dari luar koleksi (feed, komentar, foto profil) 60 + 60 MB di folder sendiri, jadi tidak pernah menggeser foto milik sendiri; yang paling lama tidak dilihat dibuang lebih dulu |
| `kept_bar.dart`, `kept_page.dart` | pita di atas halaman, tanda awan di kartu, dan halaman "Tanpa internet" (`/profile/kept`) |
| `what_waits.dart` | satu hitungan untuk semua yang belum terkirim, lewat jalan mana pun |
| `errand.dart`, `errand_rules.dart`, `errand_gate.dart`, `errand_echo.dart` | yang bukan koleksi: sebutannya, apa yang boleh menunggu dan digabung, giliran siapa, dan halaman mana yang membaca ulang sesudahnya |
| `answers.dart` | jawaban server yang terakhir, dengan yang dilakukan di sini sesudahnya |

- Halaman koleksi tidak tahu siapa yang menjawab: `KeptTransport` duduk di antara klien API dan jaringan.
- **Foto kecil** semua barang diunduh sendiri, kover lebih dulu, hanya di jaringan yang tidak dihitung kuotanya
  (`Phone.isMetered`), atau kapan saja lewat "Ambil sekarang". Foto besar tersimpan saat pernah dilihat. Kalau
  tempatnya penuh (ribuan foto), sisanya tidak diambil, dan halamannya mengatakan begitu.
- **Ditolak server** (jarang, mis. barangnya sudah tidak cocok lagi): perubahan itu dan yang bergantung padanya
  disisihkan, sisanya jalan terus. Beranda dan pita menyebutnya; di halamannya bisa dicoba lagi atau dibuang.
- **Keluar akun:** tanpa perubahan yang menunggu, semuanya dihapus dari HP. Kalau masih ada yang menunggu, app bertanya
  dulu, dan yang menunggu tetap di HP sampai akun itu masuk lagi. Hapus akun membuang semuanya.
- **Aturan yang sama di dua tempat:** `backend/tests/test_offline_cases.py` menjalankan cerita panjang di server dan
  mencatat setiap jawabannya di `offline_cases.json`; `kept_rules_test.dart` meminta jawaban yang sama dari HP. Mengubah
  aturan stok di server berarti mencatat ulang (`KEEP=1 uv run pytest tests/test_offline_cases.py`), lalu membetulkan
  `kept_rules.dart` sampai sama. `kept_whole_test.dart` menjalankan aplikasi utuh dengan koneksi yang datang dan pergi.

### Selain koleksi

Apa pun yang dikerjakan orang di app saat offline tersimpan, terhitung, tampil sebagai sudah dilakukan, dan terkirim
sendiri (keputusan 2026-12-29).

- **Cara pakainya:** `KeptCollection.errand(Errand(...), () => api.sesuatu())`. Ada koneksi: server langsung diberi
  tahu dan jawabannya kembali. Tidak ada: hasilnya `null`, dan itu artinya *beres, menyusul*. Fitur baru yang mengubah
  sesuatu di server wajib lewat sini, dengan jenisnya di `ErrandKind` dan alamatnya di `ErrandRules.fits`.
- **Tampil seketika:** `Answers` mengingat jawaban server dan menerapkan yang menunggu di atasnya. Setelah app ditutup
  yang masih ada hanya milik sendiri: profil, halaman sendiri, pengaturan, dan live yang sedang berjalan.
- **Digabung:** suka lalu batal suka sebelum server tahu tidak dikirim sama sekali (kalau permintaannya mungkin sempat
  sampai, pembatalannya tetap dikirim). Sakelar yang diubah berkali-kali jadi satu. Balasan menunggu komentarnya.
- **Giliran:** live yang diselesaikan saat offline menunggu foto terakhirnya sampai; karya yang dibagikan menunggu
  jurnalnya tersimpan.
- **Waktu kejadian** ikut dikirim (`occurred_at`) kalau berpengaruh: komentar yang diubah masih dalam batas waktunya,
  notifikasi yang datang sesudahnya tidak ikut terbaca, live berakhir pada jam sebenarnya.
- **Hanya dengan koneksi:** mulai live, stiker di live orang, membuat video, mengambil karya orang lain, PRO, masuk, dan
  mengunduh atau menghapus data. Pengingat "Waktunya menulis" dibunyikan server, jadi pilihan yang dibuat saat offline
  berlaku setelah HP online lagi.
- `errands_test.dart` memutus dan menyambung koneksi untuk semuanya.

## API (`/api/v1/collection/`)

| | |
|---|---|
| `items/` | GET daftar (`?module=`, `kind`, `inventory` = material + tool, `status`, `retired`, `draft`, `visibility`, `tag`, `q`, `archived`), POST tambah |
| `items/count/` | GET jumlah item dengan filter yang sama |
| `copy/` | GET salinan untuk HP, per bagian (`?after=` = `next` dari jawaban sebelumnya) |
| `items/{id}/` | GET detail (part + stok, pembelian, foto, `times_used`), PATCH ubah |
| `items/{id}/lots/` | GET pembelian, POST catat pembelian (stok bertambah) |
| `items/{id}/adjustments/` | POST koreksi stok / hilang |
| `items/{id}/photos/` | POST tambah foto (`photo`: token dari `/api/v1/uploads/`, `caption`) |
| `items/{id}/parts/` · `parts/{id}/` | POST tambah desain · PATCH ganti nama |
| `items/{id}/history/` | GET riwayat item, terbaru dulu, per halaman; di app potongan yang jauh dari layar dilipat |
| `items/{id}/used-in/` · `materials/` | GET dipakai di mana · dibuat dari apa |
| `lots/{id}/` | PATCH detail pembelian |
| `photos/{id}/` | PATCH caption/urutan, DELETE hapus (tercatat) |
| `photos/?ids=` | GET alamat baru untuk maks. 50 foto |
| `usages/` · `usages/{id}/reverse/` | POST pakai bahan · POST batalkan |
| `tags/` | GET hashtag milik user + jumlah item |
| `/api/v1/public/items/{id}/` | GET item yang dibagikan, tanpa login |
| `/api/v1/users/me/delete/` | POST hapus akun + semua datanya (butuh password) |

## App (Flutter)

`mobile/packages/snailog_core/lib/src/features/collection/`. Koleksi tampil di
bagian **Materials** (Owned · Wishlist · Used up), **Tools** (Owned · Wishlist · Retired) dan **Creations**
(Finished · Drafts · Archive); tiap bagian punya cari (`#hashtag` = filter tag) dan tombol + untuk
jenisnya sendiri (`items_tab.dart`, `tabs.dart`).

Tampilan: hangat, sedikit playful dan lega (`theme/app_theme.dart`): font Plus Jakarta Sans (ikut di
`assets/fonts`), halaman krem dengan kartu putih bersudut besar, tombol pil kuning berteks gelap
(`tertiary`), cokelat untuk link dan ikon (`primary`), kertas pastel ber-washi tape di home. Bar atas sewarna halaman
(`ui/tab_header.dart` di tiap tab; `HeaderLayout` menahannya di atas saat isi digulir, dan merampingkannya); halaman masuk, daftar, OTP dan reset sandi tanpa bar sama sekali.
Foto memakai rasio aslinya dengan sudut membulat (dibatasi 3:4 sampai 4:3 di grid dan feed,
`PhotoPrint`). Kontrol di `ui/controls.dart`: tab filter berbentuk pil (`FilterTabs`), langkah form
(`StepProgress`) dan sisa stok (`StockMeter`). Siput jadi logo di layar masuk dan home.

Tablet (`ui/responsive.dart`): form, detail, feed, notifikasi dan pengaturan dibatasi lebar baca
720 px di tengah (`readable()`, `ReadableWidth`; margin tetap bisa di-scroll); grid home (di bawah Feed) 2, 3 atau 6 kolom
sesuai lebar; grid item sudah menyesuaikan sendiri (maks. 220 px per kolom).

| Layar | Rute | Isi |
|---|---|---|
| Bagian | `/materials`, `/tools`, `/me` (dibuka dari grid home) | grid item per segmen; segmen meminta irisannya ke server (`module`, `kind`, `status`, `retired`, `archived`) |
| Materials / Tools kosong | `/materials`, `/tools` | penjelasan apa itu bahan dan alat, contoh, dan satu cerita pemakaian (`gear_intro.dart`; kata-katanya per hobi di `Hobby.materialExamples` / `toolExamples`) |
| Tambah material / tool / creation | `/items/new/material`, `/tool`, `/creation` (`?wishlist=1`: item `wanted`, tanpa langkah pembelian) | per langkah dengan siput berjalan di jalurnya: nama/catatan/hashtag (material: desain), struk pembelian (material/tool; total otomatis, bisa dilewati) atau bahan & alat yang dipakai (creation; desain + jumlah, dibatasi sisa stok), "How long did it take?" (creation, `minutes_spent`, boleh kosong), foto, berbagi; label gantung di atas terisi langsung |
| Ubah item | `/items/:id/edit` (creation juga `/items/:id/manage`) | langkah yang sama seperti saat menambah, urutan bebas dengan swipe atau ketuk, disimpan lewat bar Save: nama, catatan, hashtag, arsip (material: satuan + desain; material/tool: kondisi); struk pembelian atau bahan yang dipakai (creation); foto + caption; berbagi |
| Halaman karya | `/items/:id` (creation terbit) | sama untuk semua orang, dua gaya: hasil live (panggung + garis waktu) dan bukan live (langkah Photos, Materials, About), lihat `feed-and-live.md`; draft, arsip, bahan dan alat langsung ke Detail |
| Detail (bahan, alat) | `/items/:id` | label gantung dan langkah seperti di Ubah item (swipe atau ketuk): Overview (wishlist: "I bought it" mencatat pembelian; stok per desain: + desain, ganti nama, koreksi; grafik pemakaian per bulan dari `GET items/:id/use/`, ketuk kolom untuk melihat bulannya di badge; catatan; "Copy link" bila dibagikan), Used in (bisa *take back*, "Show more"), Purchase (struk, ketuk untuk ubah), Photos (caption lewat bar "Save") |
| Edit creation | `/items/:id/manage` (dari ikon pensil) | langkah yang sama dengan edit material dan tool, untuk creation live maupun bukan: foto (deretan foto kecil + "Add photo" di atas, lalu yang terpilih besar 4:3 dengan caption di bawahnya; jadikan cover / hapus, tahan lalu geser foto kecil untuk mengurutkan), nama, catatan dan hashtag, lama membuatnya (menggantikan yang terukur saat live; "Clear" mengembalikannya), bahan yang dipakai (ketuk: semua pemakaian, *take back* dengan alasan, "Use more"), siapa yang bisa melihat, sensitif, arsip. Foto dan bahan tersimpan langsung; sisanya lewat bar "Save" (hanya yang berubah yang dikirim), dan keluar dengan perubahan ditanya dulu |
| Tambah bahan ke karya | `/items/:id/use` | pilih bahan yang masih ada stok/aktif, desain, jumlah |
| Riwayat | `/items/:id/history` | ledger item sebagai jejak siput dari sekarang mundur ke hari pertama: siput ikut turun saat di-scroll dan bisa diseret untuk melompat ke tanggal lain. Setiap kejadian punya kertasnya sendiri: struk (ketuk: isi belanja), polaroid (ketuk: foto besar), bahan / karya yang dipakai (ketuk: buka; beberapa pada hari yang sama jadi satu tumpukan yang bisa dibuka), stiker koreksi stok, dan sebelum → sesudah untuk perubahan. Stiker berangka di atas menyaring per jenis. Lanjutan dimuat saat di-scroll |
| Tanpa internet | `/profile/kept` (Akun, atau ketuk pitanya) | ada koneksi atau tidak, berapa foto yang sudah di HP, isi jurnal digital, semua yang menunggu dikirim, yang ditolak |
| My stats | `/stats` | waktu, uang, karya, bahan dan alat yang paling sering dipakai, kebiasaan (jam, hari), kalender, hashtag, bahan yang belum pernah dipakai; sepanjang waktu atau rentang mana pun (lihat [stats.md](stats.md)) |
| Account | `/profile` | profil + Edit profile, keluar, hapus akun (dengan password) |

Harga diketik seperti biasa: untuk mata uang tanpa sen (IDR, JPY, …) titik dan koma adalah
pemisah ribuan ("15.000" = 15000); untuk yang lain, pemisah terakhir yang diikuti 1–2 digit
adalah desimal ("4,50" = 4.50).

Semua tulis lewat `CollectionActions` (`collection_providers.dart`), yang menyegarkan layar
terkait setelah berhasil. Teks untuk enum dan riwayat ada di `labels.dart`; nilai baru
dari server yang belum dikenal app tampil apa adanya, tidak crash.

**Yang sedang diisi tidak hilang saat HP menutup app** (`ui/unfinished.dart`). HP bermemori kecil menutup app
di belakang kamera atau app lain, tanpa memberi tahu. Form yang memakai `KeepsUnfinished` mencatat isinya
begitu app meninggalkan layar: form tambah (termasuk foto, bahan dan langkahnya), halaman ubah (hanya yang
berubah) dan catatan live yang sedang ditulis. Saat app dibuka lagi dalam 12 jam, home membuka form itu sendiri
(`GoesOn`, sekali); sesudahnya isinya masih ada kalau form yang sama dibuka, sampai 7 hari. Catatannya hilang
begitu form disimpan atau ditinggalkan, dan saat keluar akun. Foto yang baru diambil kamera diserahkan Android ke
app yang baru dibuka (`latePhoto()`): masuk ke form yang memintanya, atau ditawarkan sebagai "The photo you just
took" saat berikutnya sebuah foto diminta. Karya yang sudah sampai di server tidak dibuat dua kali: nama
permintaannya (`Idempotency-Key`) ikut dicatat.

**Kontrak API untuk client:** objek bersarang yang bisa `null` tidak dipakai di respons,
karena client Dart hasil generate tidak bisa mem-parse `null` di sana. Hook skema
(`apps/core/api/schema.py`) menggagalkan `make schema` kalau ada; pakai field skalar nullable
(contoh: `Usage.reversed_at` + `reversal_note`, bukan objek `reversal`). Enum yang nullable
juga kena aturan ini: pakai string biasa. Nama enum yang dipakai bersama dikunci di
`SPECTACULAR_SETTINGS["ENUM_NAME_OVERRIDES"]` supaya tidak berganti nama di client.

**Uji ujung ke ujung:** `make smoke` (butuh `make up` + `make dev`) menjalankan alur lengkap
lewat client Dart hasil generate terhadap server yang hidup: daftar akun, item + desain,
pembelian rupiah, unggah foto + URL bertanda tangan, pakai/batal, desain belakangan, riwayat,
berbagi dengan bahan privat tersembunyi, lalu hapus akun.
