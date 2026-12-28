# Jurnal digital (kanvas)

App: `snailog_core/lib/src/features/canvas`. Server: `backend/apps/journal`. Semuanya
ada di database, dan salinannya di HP (folder dokumen app, `journals/<akun>/`) supaya bisa dipakai
tanpa internet.

## Sakelar

| `--dart-define` | Guna |
|---|---|
| `JOURNAL_CANVAS=true` | Fiturnya ada. Bawaannya mati, jadi versi toko belum memilikinya. |
| `CANVAS_TIMINGS=true` | Versi percobaan: lama gambar dicatat di log. |

Catatan kelancaran di versi percobaan: `adb logcat | grep canvas`. `canvas ms` adalah ringkasan tiap
120 gambar; `canvas slow` adalah satu gambar yang lebih dari 60 ms, beserta apa yang sedang digambar.

## Hak

| | Gratis | PRO |
|---|---|---|
| Washi | dua jenis tanpa batas, lainnya 2 m sekali | tidak pernah habis |
| Halaman | tanpa batas | tanpa batas |
| Washi buatan sendiri | 2 | tanpa batas |
| Kertas dari foto | 2 | tanpa batas |
| Stempel dari foto | 2 (boleh dihapus, lalu diganti) | tanpa batas |
| Perangko dari foto | 20 (boleh dihapus, lalu diganti) | tanpa batas |
| Stiker dari foto | tanpa batas | tanpa batas |
| Kerangka buatan sendiri | – | ya |
| Satu halaman jadi gambar | ya | ya |
| Jurnal jadi PDF | pilih halamannya | + unduh |

Angkanya di `CanvasLimits` (`shelf.dart`). Yang sudah dibuat tetap ada setelah PRO berakhir.

## Cara kerja

- Ukuran dalam milimeter kertas. Benda tidak pernah diubah di tempat; memindahkannya membuat benda
  baru, sehingga urungkan cukup menyimpan daftar lama.
- Halaman disimpan sebagai gambar (`PagePicture`). Bila satu benda berubah, hanya bagiannya yang
  digambar ulang. Hindari `MaskFilter.blur` per benda: mahal di HP.
- Halaman yang dibuka selalu mulai dari Geser. Ketukan memilih benda dan mengeluarkan alatnya;
  ketukan di tempat kosong kembali ke Geser.
- Memotong benda dari foto: ML Kit di Android (`ThingsInPhoto.kt`), Vision di iOS 17 ke atas
  (`ThingsInPhoto.swift`), selain itu dilingkari dengan jari. Fotonya tidak keluar dari HP.
  Selama mencari dan memotong ada animasinya (`cut_moves.dart`); diketuk berarti dilewati.
- Foto utuh (`Photo`) disimpan sebagai file aslinya, `sticker_photo_….png` (isinya biasanya JPEG).
  Potongan dan gayanya hanya angka, jadi selalu bisa diubah lagi. Di layar paling besar 1400 titik,
  dan foto halaman lain dilepas dari memori.
- Potongan foto bisa diputar (`crop_page.dart`, `turned_frame.dart`, dipakai juga oleh bingkai perangko):
  dengan geseran, tombol 90° atau dua jari. Hasilnya selalu tegak. Putarannya disimpan di `tilt` (radian),
  hanya kalau tidak nol; versi lama tanpa `tilt` menampilkan potongannya tanpa putaran.
- Urutan layar: kartu di home (`journal_paper.dart`: tiga halaman terakhir dan jalan pintas) → rak buku
  → halaman satu buku (tombol halaman baru, lalu yang terbaru; nomornya tetap nomor di buku) → kanvas. Koleksi (`/canvas/things`) dan
  pembuatan stiker, stempel, kertas, washi (`makers.dart`) bisa dibuka tanpa membuka halaman.
- Halaman kecil (`thumbs.dart`) disimpan sebagai `thumb_<halaman>_<waktu ubah>.png` dan digambar satu per
  satu, hanya bila halamannya berubah. `Shelf.open()` memberi satu rak yang sama untuk semua layar.
- Halaman terakhir yang masih kosong tidak ikut di daftar: "Halaman baru" membuka yang itu.
- Stempel langsung terpilih setelah ditempel, jadi sentuhan berikutnya mengubahnya, bukan menempel
  lagi. Stempel dari foto (`stamp_page.dart`): tinta dikenali dari yang lebih gelap daripada kertas di
  sekitarnya; yang disimpan hanya bentuk tintanya, sehingga warnanya bebas. Untuk benda (koin, daun)
  ada "Potong benda": memakai pemotong stiker tanpa tepi putih, lalu tepi dan reliefnya jadi tinta.
- Warna buatan sendiri (`colour_sheet.dart`, `ownColours`) ada di depan setiap deretan warna, yang
  terbaru dulu, paling banyak 30. Ditahan berarti diubah atau dihapus.
- Sampul buku (`Cover` di `shelf.dart`, halamannya `book_page.dart`): warna, foto atau motif, stiker,
  dan label nama. Halaman yang sama untuk buku baru dan mengubah; ukuran buku tidak bisa diubah lagi.
  Foto disimpan dua kali: yang terlihat di sampul dan aslinya, supaya posisinya bisa digeser lagi.
  Keduanya dihapus saat sampul diganti.
  Hiasannya halaman tersendiri (`Book.front`, `CanvasPage(cover: …)`) di editor yang sama; tidak dihitung
  sebagai halaman buku, tetapi washi di situ tetap terpakai. Latar sampul digambar `cover.dart`.
  Label nama hilang sendiri selama sampul dihias (`Book.showsName`), kecuali dinyalakan lewat sakelarnya.
- PRO di kanvas mengikuti langganan yang sebenarnya (`hasEverythingProvider`), seperti di bagian lain app.
- Perangko dari foto (`postage_page.dart`): sampai 12 bingkai di satu foto, tiap bingkai jadi satu
  perangko. Bingkai pertama menempel sendiri di benda yang ditemukan HP, kecuali jari lebih dulu; yang
  berikutnya di benda lain yang belum berbingkai. Perangko disimpan sebagai stiker dengan id berawalan
  `post_` (`CutSticker.isPostage`): menempel, menyinkronkan, dan menghitung pemakaian berlaku sama, dan
  hanya tempatnya di koleksi yang berbeda. Gratis sampai 20; bingkainya tidak bisa lebih dari sisanya.
- Ujung washi (`TapeEnd`): sobek, lurus, miring ke dua arah, pita, runcing, bulat, zigzag. Ujung awal dan
  akhir dipilih sendiri-sendiri; berlaku untuk washi yang terpilih dan yang ditarik berikutnya.
  Disimpan sebagai `ends` di bendanya, hanya bila tidak keduanya sobek. Server menyimpannya di `extra`.
  Potongannya masuk ke dalam panjang washi, jadi hitungan rol tidak berubah.
- Washi buatan sendiri (`washi_maker.dart`): menurut susunan (`Lay`) stiker berjajar sendiri dan berulang
  sepanjang washi. Dengan "Caraku sendiri" stiker ditaruh di satu **potongan** (4 kali lebar pita) yang
  terlihat utuh di atas: tiap ketukan menaruh satu, tanpa digandakan; tempat, ukuran, dan putarannya
  bebas, boleh lewat tepi dan terpotong (`WashiSpot`, dalam lebar pita; paling banyak 24). Potongan itu
  yang berulang sepanjang washi. Disimpan sebagai `spots`; server menyimpannya di `extra`.
- Washi buatan sendiri boleh polos. Motif di seluruh pita (`WashiPrint`: kotak-kotak, gingham, garis, titik,
  segitiga…, 1–4 warna) digambar `paintPrint`. Bentuk (`shape/<bentuk>/<warna>`, dari `FrameForm`) dipasang
  seperti stiker; namanya memuat `/`, jadi tidak pernah diunggah sebagai gambar.
- Buku yang panjang dilihat 30 halaman sekaligus (`page_groups.dart`), di daftar halaman (yang terbaru
  dulu) dan di lembar buku dalam kanvas; di bawah 31 halaman barisnya tidak ada. Server menerima paling
  banyak 2.000 halaman per buku (`MAX_PAGES_IN_BOOK`).
- Jurnal jadi PDF (`journal_pdf.dart`, `pdf_page.dart`): ikon PDF di atas daftar halaman; pilih dari
  halaman berapa sampai berapa, dengan atau tanpa sampul. Dibuat di HP, tiap halaman satu JPEG 258 titik
  per inci dalam ukuran asli bukunya, warna sampai ke sudut (`flat`), ditulis langsung ke berkas. Halaman
  terakhir yang masih kosong tidak ikut. Bila ada gambar atau font yang belum sampai di HP, halamannya
  disebut dulu sebelum PDF-nya diserahkan. Satu halaman jadi gambar: titik tiga di bawah halaman.
- Kolom hashtag (`tag_spot.dart`) ada di pembuatan stiker, stempel, kertas, dan washi; bentuknya sama
  dengan form karya (`TagStickers`). Hashtag yang pernah dipakai tinggal diketuk.
- Hashtag stiker, stempel, dan washi ada di `shelf.json` (`tags`); milik washi diawali `washi:`,
  stempel `stamp:`, dan kertas `paper:`, karena semuanya bisa punya id yang sama.

## Di server

| Tabel | Isinya |
|---|---|
| `Book`, `Page` | buku dan sampulnya; halaman, urutannya, kertasnya. Hiasan sampul = halaman `front_<buku>` |
| `Thing` | satu baris per benda di halaman: washi, stiker, foto, gambar, bentuk, teks |
| `Lettering`, `Stroke` | gaya sebuah teks; tiap goresan pena (titik-titiknya satu daftar) |
| `Sticker`, `Stamp`, `Washi`, `Paper`, `Layout`, `Palette`, `Tagging`, `RollUse` | koleksi buatan sendiri |
| `Picture` | file gambar: HP → R2 langsung, tanpa lewat VPS, tanpa data lokasi |
| `Post` | siapa yang bisa melihat halaman, deskripsi dan hashtagnya, dan `Item`-nya di feed |
| `Shelf` | nomor perubahan terakhir pemiliknya (`revision`) |

- Setiap baris dikenal lewat id dari app (`key`). App bertanya "apa yang berubah sejak nomor N"
  (`GET journal/changes/`), lalu mengirim perubahannya sendiri. Dari halaman hanya benda yang berubah
  yang dikirim (`PUT journal/pages/<id>/`).
- Berubah di dua HP: digabung per benda (`merge.dart`). Benda yang sama diubah di keduanya: HP yang
  menggabungkan yang menang. Halaman yang disobek tetap hilang.
- Halaman yang sedang dibuka tidak diubah dari luar; digabung setelah ditinggalkan.
- Yang tidak dikenal (dari app yang lebih baru) disimpan di `extra` dan dikembalikan apa adanya. Jenis
  benda baru di app: naikkan `_knows` di `journal_keeper.dart`.
- `kept.json` = yang terakhir diketahui ada di server. `shelf.json` rusak: jurnal diambil lagi dari
  server, tidak dianggap dihapus.
- Hapus akun: semua baris dan file ikut hilang.
- Tes ke server asli: `flutter test test/journal_keeper_test.dart --dart-define=JOURNAL_SERVER=<alamat>
  --dart-define=JOURNAL_TOKENS=<file, satu token per baris>`. Pakai database tersendiri.

## Ke feed

Jurnal digital berdiri sendiri, terpisah dari Karyaku, tetapi bisa masuk feed.

- **Privat atau publik** dipilih saat halaman baru dimulai, dari daftar halaman maupun dari tombol `+`
  di halaman terakhir. Tandanya ada di bawah tiap halaman: Privat, Draf (publik, belum ditampilkan),
  Publik. Di halaman yang terbuka, gembok atau bola dunia ada di sebelah nomornya.
- Keluar dari halaman publik yang belum tampil: satu lembar berisi deskripsi singkat dan hashtag, lalu
  **Tampilkan sekarang** atau **Nanti saja**. Tidak ada isian lain dan tidak ada foto tambahan.
- Perubahan di halaman publik ikut tampil sendiri begitu halamannya ditinggalkan (`showing.dart`:
  gambar `shown_<halaman>_<isi>` dan versi kecilnya, dibuat hanya kalau isinya berubah).
- Titik tiga: lihat di feed, ubah deskripsi dan hashtag, jadikan privat atau publik, robek. Jadi privat:
  hilang dari feed, love-nya tersimpan. Disobek: hilang untuk seterusnya, gambarnya ikut dihapus.
- Di server (`apps/journal/showing.py`) halaman yang tampil adalah `Item` berjenis `page`: love, koleksi,
  stiker, lapor, tautan, dan notifikasi berlaku sama. Ia tidak pernah muncul di daftar karya, dan nama
  bukunya tidak ikut terkirim ke orang lain.
- Feed memberi badge: **Live**, **Jurnal fisik**, atau **Jurnal digital**. Halaman detailnya sendiri
  (`page_detail.dart`): halamannya utuh, bisa diperbesar.
- Di kartu feed ada tombol **Perbesar**: langsung ke layar penuh (`page_viewer.dart`), tanpa lewat
  halaman detail.
- Saringan di feed: Semua, Live, Jurnal fisik, Jurnal digital (`?show=`). Di profil, Jurnal digital punya
  tab sendiri.
- **Beberapa halaman dalam satu kiriman**: halaman pertama ditambah paling banyak 9 lainnya dari buku
  yang sama, dibalik seperti buku (`book_turn.dart`). Halaman yang ikut tidak punya kiriman sendiri.
- **Rekaman pembuatan** (`recording.dart`): semua yang dilakukan di halaman dicatat selama dibuka,
  termasuk menggeser, memutar, membuang, undo dan redo. Bukan video, melainkan perubahan tiap benda,
  jadi kecil dan tetap tajam. Satu file per kali buka, disimpan di HP lalu di server
  (`Recording`); tidak pernah berubah setelah selesai. Hilang bersama halamannya.
  - Orang lain hanya bisa memutarnya kalau pemiliknya menyalakan sakelarnya, karena yang dibuang dan
    dibatalkan ikut terlihat. Pemiliknya bisa menonton dulu (`making_page.dart`).
  - Jeda berpikir dipotong. Sampai 30 detik kerja diputar apa adanya; lebih lama dari itu dipercepat
    (20 menit kerja menjadi sekitar 1¾ menit). Bisa dijeda, digeser, 0,1×, 0,25×, 0,5×, 1×, 2× atau 4×.
  - Halaman dari sebelum ada rekaman mendapat satu rekaman dari isinya (`recordAsItIs`, saat
    prosesnya ditampilkan): benda demi benda, setajam halamannya. Lembar 24 tahap (`making`,
    akhiran `_m`) tidak dibuat atau dipakai lagi; server masih mengenalnya.
- **Pakai tata letak ini**: yang dikirim ke server hanya kotak kosong dari foto, bingkai dan teks;
  isinya tidak pernah ikut.
- **Yang dipakai**: tombol di bawah halaman membuka daftarnya (lihat di bawah). Menyala sejak awal;
  pemiliknya bisa mematikannya saat membagikan (`unlisted`). Ke server hanya terkirim jenis, id dan
  jumlahnya (`used`) serta satu gambar kecil berisi rupanya (akhiran `_u`), jadi orang lain tidak
  mendapat file stiker aslinya. Hashtag pribadi tidak ikut.
- Ruang untuk tombol-tombol di bawah halaman ada sejak awal, supaya halamannya tidak melompat.
- Reaksi langsung terlihat sebelum server menjawab, sama di semua tempat, dan dikirim berurutan
  (`ReactionsNow`).

## Yang dipakai

Dihitung di HP dari isi halaman (`used.dart`), jadi halaman lama ikut dan tidak perlu internet.

- Washi dalam cm (ukuran halaman dalam milimeter asli), stiker, stempel, foto dan bentuk dalam jumlah;
  pena, font dan kertas hanya disebut. Garis kerangka dan tata letak tidak dihitung. Stempel tanggal
  dengan tanggal lain tetap satu stempel.
- Yang dihitung adalah yang menempel sekarang. Sisa gulungan tetap dihitung seperti biasa, termasuk
  dari halaman yang sudah disobek.
- **Per halaman**: di kanvas lewat lembar Kertas, atau lewat titik tiga di daftar halaman. Di kanvas,
  mengetuk satu benda memilih semua yang sama di halaman. **Per buku**: ikon daftar di atas daftar
  halaman; sampulnya ikut dihitung.
- **Statistikku**: jumlah halaman dan panjang washi untuk semua; grafik per bulan, yang paling sering
  dipakai dan warna dengan PRO. Bulannya dibaca dari id halaman, yang diawali waktu pembuatannya.

## Sebelum dirilis

- [x] **Tersimpan di server.** Lihat "Di server" di bawah.
- [ ] File foto yang sudah dilepas dari halaman tetap ada di HP; belum ada yang membersihkannya.
- [ ] Diuji di iPhone sungguhan; pemotongnya baru dicoba di Mac.
- [ ] Terjemahan selain Indonesia ditulis mesin dan belum dibaca penutur aslinya.
- [ ] Teks di bawah masuk ke situs, bersamaan dengan versi app yang memilikinya.
- [ ] `JOURNAL_CANVAS=true` di build toko, tanpa `CANVAS_TIMINGS`.

### Draf halaman depan

> **A journal page, made with your fingers.** Pull washi off the roll and tear it. Turn a photo into a
> sticker: your phone cuts it out by itself. Dab ink with a sponge, stamp the date, write in the font
> you like. Or put a whole photo on it, as a print, a polaroid or under a strip of tape.

### Draf halaman bantuan

> **How do I move something on the page?** Tap it, then drag it. Tap beside it when you're done. Until
> you tap something, dragging only moves the page.
>
> **How do I put a photo on the page?** Under Stickers, tap Photo and take one or pick one. Then
> choose how it looks. With Cut out you make a sticker of what's in the photo instead.
>
> **I found something nice, but I have no time to decorate.** Tap Sticker, Ink stamp or Paper on the
> home page and take the photo. It's kept in your collection until you need it.
>
> **Can I change the cover of my journal?** Yes. Hold the book, or open it and tap the pencil. Pick a
> colour, a photo or a pattern. Tap Decorate like a page to put stickers, washi and words on it.
>
> **How do I find a sticker among so many?** Tap See more and pick a kind at the top. Hold a sticker
> or a roll of washi to give it a hashtag of your own.
>
> **Can I use a stamp I have on paper?** Yes. Pick Ink stamp among the pens, tap Make and photograph
> its print. Only the ink stays, and you can stamp it in any colour. For a thing, like a coin or a
> leaf, tap Cut out the thing: the stamp gets its shape.
>
> **Why did my washi run out?** Two kinds never do. Every other roll has 2 metres. With PRO, none of
> them runs out.
>
> **Where is my journal kept?** In your account, and on your phone so it works without internet.
> Nobody else can see it. On a new phone, sign in and it's all there.
>
> **Can others see a page of my digital journal?** Only if you want. When you start a page you choose
> private or public. Leaving a public page you can add a few words and hashtags, and show it in the
> feed. Tap the dots below a page to change your mind.
>
> **Can I show several pages at once?** Yes. Choose them under More pages in this post. Others turn
> them like the pages of a book.
>
> **Can others see how I made a page?** Only if you turn on Show how it was made. Then they see
> everything you did, also what you undid, threw away or covered. Tap Watch it first to check.
>
> **Can I print my digital journal?** Yes, with PRO. Open the journal and tap the PDF icon at the top.
> Choose the pages, with or without the cover, and save or send the PDF. Each page has the real size of
> your book. A single page as a picture is free: tap its three dots, then Save as a picture.
>
> **What did I use on a page?** Open the page's three dots and tap What was used. You see the washi in
> centimetres, and how many stickers and stamps. Others can see that too, unless you turn off Show
> what was used when you share the page.
>
> **I like how someone arranged their page.** Tap Use this layout. You get a new page with empty
> frames in the same places. Nothing of theirs is copied.

### Draf kebijakan privasi

> **Journal pages.** The pages you decorate, the photos on them, and the stickers, stamps and paper you
> make from photos are kept in your account on our server, so you can go on with them on another
> phone. Only you can see them, unless you make a page public and show it in the feed. How you
> made a page is recorded with it, also what you took away again; others see that only if you turn it
> on for that page. Photos
> are sent without the place where they were taken. All of it is deleted with your account. Things are
> cut out of photos on the phone itself; on Android, Google Play services downloads the model for that
> once.
>
> **Fonts.** The first time you pick a font, the app downloads it from Google Fonts. Google then sees
> your IP address and which font was asked for.

## Nama menu: Jurnal fisik

Menu, judul, tab profil, saringan, dan badge yang dulu bernama "Karya" (Creations) sekarang
"Jurnal fisik" (Paper journal), pasangan "Jurnal digital". "Karya" masih dipakai sebagai kata
biasa untuk hasil buatan, misalnya "49 karya". Panduan di situs masih menyebut "Karya", karena
begitulah namanya di versi yang sudah terbit; ganti `site/templates/panduan.html` bersama rilis
berikutnya.

## Lama pengerjaan

- Dihitung dari rekaman, jadi halaman yang sudah direkam ikut punya durasi: dari perubahan pertama
  sampai yang terakhir. Jeda dihitung paling lama satu menit, goresan panjang dihitung penuh. Hanya
  melihat halaman tidak dihitung.
- Aplikasi dan server menghitung dengan cara yang sama: `Recorder._count` dan `recordings.seconds_in`;
  ubah keduanya bersamaan. Saat halaman ditutup, `end` ditulis di rekaman supaya detik terakhir ikut.
- `times.json` menyimpan detik per potongan rekaman; yang dibuat di HP lain datang dari `journal/times/`.
- Terlihat di atas halaman saat dihias (jam kecil), di menu titik tiga, di atas daftar halaman (total
  buku), di Statistik (bersama jurnal kertas), dan di feed. Mematikan "Yang dipakai" juga
  menyembunyikan durasinya dari orang lain.

## Buatanku di profil

- Tab "Buatanku" (di profil orang lain "Buatan sendiri", hanya kalau ada isinya): washi, perangko,
  stiker, dan stempel buatan sendiri. Semuanya privat sampai dipilih satu per satu: hanya dilihat, atau
  boleh dipakai orang lain.
- Server tidak menyimpan salinan: `Made` hanya menunjuk ke barang pemiliknya (`apps/journal/made.py`).
  Washi yang diubah ikut berubah di profil; yang dihapus hilang dari profil.
- Yang diambil (`Taking`) menjadi milik si pengambil, dengan nama berakhiran `_took`: tidak memakan
  jatah gratis, tidak bisa dipamerkan sebagai buatan sendiri, dan tetap ada walau pembuatnya berhenti
  memamerkan. Washi sendiri yang memakai stiker ambilan hanya bisa dipamerkan untuk dilihat.
- "Dibuat oleh @nama" ada di lembar hashtag barang ambilan. Hanya pembuatnya yang melihat berapa orang
  yang mengambil.
- Bisa dilaporkan; moderator menurunkan barang itu saja, atau menangguhkan orangnya.
- Untuk teks privasi: stiker yang dipamerkan bisa dilihat semua orang yang punya akun, dan yang boleh
  dipakai tersalin ke jurnal orang lain.

- Filter per jenis dengan jumlahnya, dan 30 per halaman (`MadePagination`). "Pilih yang dipamerkan"
  punya filter yang sama, ditambah "Di profilku".

## Template siap pakai

- 15 tata letak bawaan ditambah halaman kosong (`skeletons.dart`), gratis untuk semua: minggu, hari, kebiasaan, bulan,
  resep, menu seminggu, belanja, perjalanan, film, buku, suasana hati, syukur, impian, ulang tahun, dan
  pengeluaran. Digambar dari ukuran bukunya dan bahasa aplikasi, terkunci, dan mengikuti warna kertas.
- `test/skeletons_test.dart` memeriksa semuanya di setiap ukuran buku dan 13 bahasa. Lihat gambarnya
  dengan `--dart-define=SHOTS=...` sebelum menambah yang baru.

## Video cara halaman dibuat

- Dari layar "Tonton" sebuah halaman, tombol "Video": tegak 9:16 (720×1280, 30 gambar per detik), 15 atau
  30 detik, tanpa suara. Dua detik terakhir halaman jadinya diam. Rekaman yang pendek tidak dimolorkan.
- Digambar dari rekaman yang sama (`film.dart`) dan disusun di HP (`Film.kt`, `Film.swift`, saluran
  `snailog/film`): tidak lewat server, tanpa batas jumlah. Gambar yang sama tidak digambar ulang.
- Gratis dengan logo snailog kecil, PRO tanpa logo. Hanya untuk halaman sendiri.
- Filenya satu di folder sementara (`snailog_film.mp4`), ditimpa oleh video berikutnya.
- Versi iOS sudah ditulis dan lolos pemeriksaan tipe, belum pernah dijalankan.

## Kalau isinya ratusan

- Gambar di daftar dibaca kecil, dan hanya 240 terakhir yang disimpan di memori (`SmallPictures`,
  `editor.small`). Ukuran penuh (`editor.picture`) hanya untuk halamannya sendiri.
- Baris memuat 10, sisanya di "Lainnya", termasuk kertas dari foto dan tata letak sendiri.
- Hashtag: yang paling sering dipakai tampil dulu (12), sisanya dicari dengan mengetik.
- Diuji dengan ratusan isi di `test/hundreds_test.dart` dan `test/made_test.dart`.

## Hashtag di feed

- Setiap hashtag bisa diketuk (`TagWords`) dan punya halaman (`/feed/tags/<nama>`). Halaman pencarian
  memuat yang diikuti dan yang ramai.
- Ramai = jumlah **orang** yang memakainya dalam 7 hari (`BUSY_DAYS`), bukan jumlah kiriman.
- `QuietTag` di admin menyembunyikan hashtag dari daftar ramai dan pencarian. Paling banyak 100 diikuti.

## Tantangan mingguan

- Satu tema untuk seluruh dunia, ganti setiap Senin 00.00 UTC. Tanpa pemenang.
- 52 tema dalam 13 bahasa ada di `backend/apps/feed/challenges.json` (dimasukkan sekali oleh migrasi 0007);
  setelah itu diubah atau ditambah di admin (`Challenge`). Yang paling lama tidak muncul dipilih berikutnya.
- Untuk memilih tema suatu minggu sendiri, tambahkan `ChallengeWeek` di admin sebelum minggu itu mulai.
- Ikut = membagikan sesuatu dengan hashtag-nya di minggu itu. Kirimannya mendapat cap judul tantangan.
