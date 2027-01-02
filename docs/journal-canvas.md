# Jurnal digital (kanvas)

App: `snailog_core/lib/src/features/canvas`. Server: `backend/apps/journal`. Semuanya
ada di database, dan salinannya di HP (folder dokumen app, `journals/<akun>/`) supaya bisa dipakai
tanpa internet.

## Sakelar

| `--dart-define` | Guna |
|---|---|
| `JOURNAL_CANVAS=true` | Fiturnya ada, di versi toko mulai 1.3.0 (`make release-android` menyalakannya). Di web mati. |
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

- **Warna aplikasi.** Meja di belakang halaman (`journalTable`), pegangan benda yang dipilih, garis potong, dan pita baris
  tulis ikut warna yang dipilih orang (`AppPalette`), terang dan gelap. Isi halaman tidak: itu karya orangnya. Planner dan
  buku baru dimulai dengan warna itu (`planColourFor`, `_coverFor`); yang sudah ada tetap. Warna tetap di kode harus
  punya padanan di `_dyes` dan dipakai dengan `.of(context)`.
- Ukuran dalam milimeter kertas. Benda tidak pernah diubah di tempat; memindahkannya membuat benda
  baru, sehingga urungkan cukup menyimpan daftar lama.
- Halaman disimpan sebagai gambar (`PagePicture`). Bila satu benda berubah, hanya bagiannya yang
  digambar ulang. Hindari `MaskFilter.blur` per benda: mahal di HP.
- **Digambar bertahap.** Ribuan goresan dalam satu `toImage` membuat GPU HP murah menyerah (Adreno 618:
  gambar kosong atau app tertutup). `inGoes` membagi isi halaman menurut beratnya (paling banyak 160 per
  tahap), `paintedInGoes` dan `paintedInTime` menumpuk tahap itu. Titik dan garis yang berulang digambar sekali
  dengan `drawPoints`, bukan satu per satu.
- Halaman yang dibuka selalu mulai dari Geser. Ketukan memilih benda dan mengeluarkan alatnya;
  ketukan di tempat kosong kembali ke Geser.
- **Garis lurus**: jari yang berhenti ½ detik di ujung garis yang hampir lurus membuatnya lurus; selama
  belum dilepas ujungnya masih ikut jari, dan dekat mendatar atau tegak ia menempel ke situ.
- **Stylus**: tekanan mengatur tebal, kemiringan melebarkan pensil dan krayon (`Stroke.flat`), tombolnya
  jadi penghapus selama ditekan, dan saat melayang ujungnya sudah terlihat. Mouse dan jari tidak punya
  tekanan.
- **Campur warna** ada di bilah bawah (`ColourMixer`, tinggi 212), bukan lembar di atas halaman: halaman
  bergeser sedikit dan tetap terlihat, benda yang dipilih langsung berganti warna selama digeser
  (`beginMix`/`mixed`/`endMix` di `editor.dart`, satu langkah undo), ✓ memakai dan menyimpan warnanya,
  silang atau tombol kembali memulangkan semuanya. Lembar lama (`mixColour`) hanya untuk tempat tanpa
  halaman di bawahnya: pembuat washi, sampul buku, perangko, wajah mood.
- **Pipet** di sana (`colour_sheet.dart`): sentuh halaman yang sedang dikerjakan, dengan kaca pembesar.
- Memotong benda dari foto: ML Kit di Android (`ThingsInPhoto.kt`), Vision di iOS 17 ke atas
  (`ThingsInPhoto.swift`), selain itu dilingkari dengan jari. Fotonya tidak keluar dari HP.
  Selama mencari dan memotong ada animasinya (`cut_moves.dart`); diketuk berarti dilewati.
- Foto utuh (`Photo`) disimpan sebagai file aslinya, `sticker_photo_….png` (isinya biasanya JPEG).
  Potongan dan gayanya hanya angka, jadi selalu bisa diubah lagi. Di layar paling besar 1400 titik,
  dan foto halaman lain dilepas dari memori.
- Potongan foto bisa diputar (`crop_page.dart`, `turned_frame.dart`, dipakai juga oleh bingkai perangko):
  dengan geseran, tombol 90° atau dua jari. Hasilnya selalu tegak. Putarannya disimpan di `tilt` (radian),
  hanya kalau tidak nol; versi lama tanpa `tilt` menampilkan potongannya tanpa putaran.
- **Tidak ada tombol tetap di atas halaman.** Rekam suara, jam, dan **Pas** ada di baris tipis di bawah bilah atas
  (`_TopBar`), di luar halaman. Selama ada benda yang dipilih, baris alat berganti jadi Salin, Buang, Naik, Turun,
  Kunci, dan ✓ Selesai (`_Choices`); setelah ✓ alatnya kembali. Panel **Atur** (warna, tebal, ujung washi, gaya huruf) juga mengisi panel bawah, bukan mengambang di atas
  halaman: tingginya tidak boleh lebih dari `_Dock.height`. ✓ di ujung baris pertamanya, tanpa
  teks, menutup panel itu. Untuk bentuk: baris pertama jenis gradasi dan isi/garis, lalu kedua warnanya berurutan. Petunjuk dan pesan singkat tampil sebentar di
  baris tipis itu (`_ForAMoment`), hilang kalau diketuk; tombol berhenti merekam tetap ada selama merekam.
- **Atur menampilkan benda yang dipilih**, bukan setelan untuk yang berikutnya: `rollNow`, `widthNow`, `endsNow`,
  `nibNow`, `nibSizeNow`, `inkNow`, `stampNow`, `frameNow` di `CanvasEditor`. Yang diubah di sana mengubah benda itu dan
  juga yang berikutnya. Bentuk yang bergaris membuka pilihan garisnya, dan baris warna membuka di warna yang dipakai.
- **Gulungan dan cap untuk yang dipilih** (`pickRoll`, `pickStamp`): dengan washi atau cap terpilih, mengetuk
  yang lain mengganti benda itu; sisa gulungan ikut dihitung (kurang → "Only … cm left."). Tanpa yang
  terpilih, itu untuk yang berikutnya. Urutan deretnya tidak berubah selama terbuka (`_AsOpened`).
- **Kotak garis** sekali pakai: begitu digambar, kotaknya terpilih dan `boxing` mati.
- **Sisi bentuk ditarik** (`sides`, `_reshape`): panjang dan lebar sendiri-sendiri, sisi seberangnya diam, tebal
  garis tetap; yang tidak miring menempel ke titik kertas (2,5 mm). Ukurannya (mm) tampil di strip atas selama
  ditarik (`measured`). Sudut tetap untuk memperbesar dan memutar.
- **Sudut kotak** (`_cornerSettings`, tombol Sudut di `_Choices`, hanya bila yang terpilih kotak semua): empat
  kebulatan (`CanvasEditor.rounds`: 0, 1,6, 5 mm, penuh) dan sudut mana yang bulat. `Frame.square` = sudut yang
  siku (1, 2, 4, 8 searah jarum jam dari kiri atas; server: `Thing.square_corners`). Selama panelnya terbuka
  (`cornering`) pegangan dan garis pilihannya tidak digambar. Kotak berikutnya ikut kebulatannya, tidak ikut sudut sikunya.
- **Garis bentuk** (`_FrameSettings`): isi (`filled`, `blend`) dan garis (`line`) berdiri sendiri. Tombol kotak di
  samping ✓ membuka pilihan garis: tanpa, 0,6, 1,2, 2,4, atau 4 mm (`wide`, `Thing.line_width`), warnanya, dan
  isi dan garis atau hanya garis. Tebalnya tetap walau bentuknya dibesarkan. `wide` hanya disimpan kalau bukan 0,6,
  jadi bentuk lama tidak berubah; aplikasi lama menampilkan garisnya setipis dulu.
- **Gunting** (`scissors_page.dart`, `photo_cuts.dart`): jari melingkari bagian foto dengan bentuk bebas, atau
  HP mencarikan bendanya. Bagian itu lepas jadi potongan, dan fotonya berlubang. Keduanya tetap `Photo` dengan
  `picture` yang sama; yang disimpan hanya garisnya, dalam ukuran foto 0 sampai 1: `holes` di foto yang
  berlubang, `piece` dan `edge` (`plain`, `white`, `torn`) di potongannya. Jadi file fotonya tidak pernah berubah,
  dan lubangnya ikut digeser, diputar, dipotong, dan diduplikat, juga di PDF dan rekaman.
  - Tepi lubang mengikuti tepi potongannya (`rims`, satu per lubang). Sobekannya dihitung dari garis dan nama fotonya
    (`_raggedOf`), jadi di potongan dan di lubang selalu sama dan pas satu sama lain.
  - Paling banyak 160 titik per garis (`keptCut`), dibulatkan sama di lubang dan potongan, karena
    **Kembalikan** mencari lubangnya dengan garis yang persis sama (`sameCut`).
  - Ketukan di lubang mengenai apa yang ada di bawahnya; di luar garis potongan juga.
  - Potongan tidak dihitung sebagai satu foto lagi (`usedOn`) dan bukan kotak di tata letak (`layoutOf`).
  - **Jadi stiker** membuat gambar baru di laci; tanpa itu potongannya hanya ada di halaman itu.
- Urutan layar: kartu di home (`journal_paper.dart`: tiga halaman terakhir dan jalan pintas) → rak buku
  → halaman satu buku (tombol halaman baru, lalu yang terbaru; nomornya tetap nomor di buku) → kanvas. Koleksi (`/canvas/things`) dan
  pembuatan stiker, stempel, kertas, washi (`makers.dart`) bisa dibuka tanpa membuka halaman.
- Halaman kecil (`thumbs.dart`) disimpan sebagai `thumb_<halaman>_<waktu ubah>.png` dan digambar satu per
  satu, hanya bila halamannya berubah. `Shelf.open()` memberi satu rak yang sama untuk semua layar.
- Halaman terakhir yang masih kosong tidak ikut di daftar: "Halaman baru" membuka yang itu.
- **Halaman baru dari home** dan jalan pintas kamera: dengan lebih dari satu jurnal ditanya dulu mau
  masuk ke mana (`journal_choice.dart`), yang paling sering dipakai di atas (`booksByUse`), dengan pencarian
  dan "Lainnya". Dengan satu jurnal langsung terbuka.
- **Kotak teks** (`Words`): sudutnya memperbesar dan memutar semuanya; batang di tengah tiap sisi hanya mengubah
  kotaknya (`CanvasEditor.sides`), hurufnya tetap dan teksnya turun sendiri ke baris berikutnya. Sisi di seberangnya
  diam. Paling sempit selebar kata terpanjang, paling rendah setinggi teksnya; yang dibuat lebih tinggi tetap setinggi itu.
  Sejak itu lebarnya tidak mengikuti ketikan lagi (`fitted: false`).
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
- **Tempat sampah** (`shelf_bin.dart`, `bin_page.dart`): halaman yang dibuang pindah ke `Shelf.bin` selama
  30 hari, lengkap dengan rekaman, suara, nama, dan kirimannya. Halaman ada di buku kecil sendiri dengan id
  `thrown_<halaman>`: id-nya selalu sama, jadi dua HP yang membuang halaman yang sama tidak membuat dua.
  Jurnal utuh tetap dirinya sendiri, hanya bertanda `Book.thrown`.
  - Membuang tidak bertanya; di bawah layar ada **Batalkan**. Hanya membuang seluruh jurnal yang ditanya dulu.
  - Yang bisa dilihat orang lain tidak terlihat lagi dan kembali sebagai privat. Love-nya tetap tersimpan.
  - Jurnal asalnya sudah tidak ada: ditanya mau masuk ke jurnal mana.
  - Washi di halaman yang dibuang tetap terhitung, juga setelah hilang selamanya (`burn`).
  - Yang menghapus setelah 30 hari hanya server (`empty_bins`, tiap malam): tanggal di HP bisa salah.
  - Halaman yang tidak ada di jurnal mana pun, padahal tidak dibuang (dua HP bersamaan), muncul di sini.
- **Pindah, urutkan, salin** (`page_moves.dart`): di daftar halaman, tahan satu halaman lalu geser; garis
  menunjukkan tempatnya, dan daftar bergulir sendiri di dekat tepi. Halaman yang ditahan juga terpilih; ketuk
  yang lain untuk memilih beberapa sekaligus, lintas kelompok 30 halaman. Untuk jurnal lain atau tempat yang
  jauh ada layar tersendiri dengan deretan halaman dan penggeser. Ke jurnal berukuran lain, isinya dikecilkan
  atau dibesarkan supaya muat (`fitted`), juga di rekaman pembuatannya. Semuanya bisa dibatalkan.
  Salinan selalu privat dan bertanggal hari ini; tanpa PRO washi-nya harus cukup (`lackingFor`).
- **Nama dan tanggal halaman** (`PageLabel`, `Shelf.labels`): tanggal bawaannya hari halaman itu mulai diisi;
  dari lembar titik tiga bisa diganti, juga ke hari yang akan datang. Tampil di bawah setiap halaman.
- **Penanda** (`page_tabs.dart`, `PageTab` di `PageLabel`): lidah berwarna di atas halaman, dengan kata pendek
  atau kosong. Yang ditandai juga tampil di baris "Ditandai" paling atas (disaring per penanda, bisa dilipat);
  urutan di jurnal tidak berubah. Dari lembar titik tiga, pilihan beberapa halaman, dan lembar buku di kanvas.
  Selalu di luar kertas: tidak ada di PDF, gambar yang dibagikan, atau halaman publik. Ikut saat halaman
  dipindah atau dikembalikan dari tempat sampah; salinan tidak ditandai. Di pencarian ada untuk semua jurnal.
- **Planner** (`planner*.dart`, `plan_page.dart`, `plan_wide.dart`, `shelf_plans.dart`): buku berjenis planner,
  satu halaman per hari, minggu, bulan, atau tahun yang diisi. Isinya data, bukan gambar: jadwal, tugas, catatan (`PlanEntry`), yang berulang (`Routine`),
  kebiasaan (`Habit`, `HabitDay`, `HabitIcon`), suasana hati (`Mood`, `MoodIcon`), dan rupa kotak centang
  (`BoxIcon`) masing-masing satu baris di server.
  Di HP: `plans.json`.
  - **Setiap planner berdiri sendiri**: kebiasaan, centangnya, suasana hati, dan rupanya milik satu planner (`planner`
    di barisnya; kuncinya `<buku>_<id>`, di halaman cukup id-nya). Planner pertama dimulai dengan empat contoh
    kebiasaan, yang berikutnya kosong; bisa disalin dari planner lain (`copyHabits`: nama dan rupa, bukan
    centangnya). Ikut ke tempat sampah bersama planner-nya, dan hilang saat planner itu dihapus selamanya.
  - Baris tanpa `planner` berasal dari masa semuanya sama di setiap planner. `Plans.share()` menyalinnya sekali ke
    semua planner (juga yang di tempat sampah), dengan kunci yang sama di HP mana pun, lalu menghapus yang lama.
  - Planner punya halaman sendiri (`PlannersPage`, `/canvas/planners`) dan tidak ada di halaman Jurnal; di lembar
    buku pada kanvas juga hanya buku sejenis yang tampil (`Shelf.planners`, `Shelf.journals`). Pencarian dan
    tempat sampah tetap untuk keduanya. Selalu ada satu jurnal, juga untuk yang hanya memakai planner.
  - Card di home (`planner_paper.dart`, `PlannerToday`) dibaca ulang setiap ada rencana yang berubah
    (`Shelf.planned`), saat aplikasi dibuka lagi, dan saat jadwal terdekat sudah lewat.
  - `PlanPage` menyusun halamannya dari data dan gaya (`PlanLook`). Benda bernama `plan.<peran>.<tempat>`;
    `printed` berarti belum pernah diubah tangan. Yang diubah (dipindah, diputar, diwarnai) tetap begitu, dan
    kata-katanya tetap mengikuti data. Di mana pun letaknya, datanya tidak berubah.
  - Teks jadwal yang dibuang dari halaman menghapus jadwalnya (bisa dibatalkan). Jam, lonceng, dan garis hanya
    hilang dari halaman itu (`Paper.gone`). Hari dan tanggal selalu mengikuti halamannya.
  - Ketuk biasa untuk mengisi; "Hias halaman" membuka kanvas. "Semua begini" berlaku untuk semua yang sejenis,
    "Pakai susunan ini" untuk halaman mulai hari itu (halaman contoh `pattern_<buku>`), "Gaya planner"
    mengembalikan. Tempelan sendiri tidak ikut. Washi bawaan gaya tidak memakai gulungan.
  - Yang mengubah lebih dari yang terlihat, yang terlihat atau hilang bagi orang lain, dan yang tidak bisa
    dikembalikan selalu bertanya dulu lewat `surely()` (`lib/src/ui/surely.dart`, berlaku di seluruh aplikasi):
    apa yang berubah, berapa halaman, apa yang tetap, dan apakah bisa dibatalkan. Hal kecil yang mudah
    dibatalkan tidak bertanya; cukup pemberitahuan dengan "Batalkan".
  - **Mingguan dan bulanan** (`PlanLook.each`, dipilih saat membuat buku dan tidak bisa diganti sesudahnya). Halaman
    bernama hari pertamanya: `plan_<buku>_<Senin>` atau `plan_<buku>_<tanggal 1>`; dari hari mana pun lewat
    `Shelf.pageOf`. Isinya tetap milik harinya masing-masing; hanya catatan yang disimpan di hari pertama.
    - Nama benda di hari tertentu diawali tempatnya: `d0`–`d6` (Senin–Minggu) atau `c00`–`c41` (kotak di kisi bulan),
      misalnya `plan.say.d3-0900`. Karena itu "Pakai susunan ini" cocok juga di minggu dan bulan berikutnya.
    - Teks yang tidak muat hanya tampil awalnya ("…"), dan yang tidak kebagian baris jadi "+n". Yang terpotong tidak
      pernah menimpa isinya (`_isOf`), saat diubah yang muncul teks lengkapnya (`PlanPage.entryOf`), dan pencarian
      membaca datanya, bukan halamannya.
    - Suasana hati per hari dikenali dari `group` bendanya (`plan.feel.d3-happy`), jadi tempatnya tetap walaupun
      suasananya diganti.
    - Minggu: baris ditulisi langsung, kotak dan bulatan kebiasaan dicentang langsung. Ketuk nama hari (minggu) atau
      kotak mana pun (bulan) membuka lembar hari itu (`_DaySheet`); ketuk ikon kebiasaan membuka semua harinya.
    - Tugas yang belum selesai di seluruh minggu atau bulan sebelumnya ditawarkan untuk dibawa ke hari ini.
  - **Tahunan** (`plan_year.dart`): dua belas kotak (`m00`–`m11`). Tugasnya untuk satu bulan, disimpan di tanggal 1-nya;
    jadwal tetap punya hari. Kebiasaan hanya dari planner yang dihimpun: satu titik per bulan, makin besar makin sering,
    dan "52/365" di ujungnya. Deretan tahun dan kalendernya dimulai dari tahun lalu.
  - **Menghimpun** (`PlanLook.gathers`, `Gathered`, `plan_gather.dart`, `planner_gather.dart`): yang setingkat berdiri
    sendiri, yang lebih tinggi menghimpun yang lebih rendah. Orangnya yang memilih planner mana (paling banyak 24), lewat
    "Himpun dari planner lain" di bawah halaman atau saat membuat planner.
    - Hanya dibaca saat menyusun halaman; tidak ada data yang disalin atau berubah. Ikut juga yang dihimpun oleh yang
      dihimpun, masing-masing sekali (`Plans.sourcesOf`), dan hanya yang halamannya lebih pendek, jadi tidak bisa berputar.
    - Suasana hati berdampingan, tidak pernah dilebur. Dilingkari warna planner-nya; warna itu sama di minggu, bulan, dan
      tahun (`Plans.coloursOf`). Di samping nama planner: suasana yang paling sering (kalau seri, yang lebih senang).
    - Yang berulang setiap hari tidak ditampilkan di bulan dan tahun. Catatan planner lain tidak ikut.
    - Nama bendanya `plan.got…` (`isGathered`); asalnya di `PlanPage.origins`, tidak pernah di `spots`, jadi tidak bisa
      ditulisi dari sini. Ketukan membuka halaman asalnya. Letak dan rupanya boleh diubah seperti benda lain.
    - Orang lain tidak pernah melihatnya: `forOthers` membuangnya dari halaman publik, gambar, video cara membuat, dan
      tata letak; rekaman halaman tidak mencatatnya sama sekali.
    - Yang berubah di satu planner menandai halaman semua penghimpunnya (`Plans.gatherersOf`), juga saat planner itu
      diganti namanya, dibuang, atau kembali.
    - Halaman yang hanya berisi himpunan masuk ke buku saat diperlukan (`Shelf.bringGathered`): sebelum "Semua halaman"
      dan PDF.
  - Halamannya tidak dipindah, dibuang satu per satu, atau ditambah sendiri; jurnal lain tidak bisa menaruh
    halaman di planner.
  - Pengingat (`plan_rings.dart`) dibunyikan HP sendiri, juga tanpa internet: 120 yang terdekat (60 di iPhone)
    didaftarkan setiap kali ada yang berubah atau aplikasi dibuka, dan lagi setelah HP dinyalakan ulang. Tugas
    yang sudah dicentang tetap berbunyi. Tepat di menitnya perlu izin alarm Android (`SCHEDULE_EXACT_ALARM`);
    tanpa itu bisa terlambat, paling lama satu jam. Dengan izin itu dipasang sebagai alarm jam (`alarmClock`, ada ikon
    alarm di bilah status): ColorOS (OPPO) melonggarkan `exactAllowWhileIdle` (1 Januari 2027: 08.45 berbunyi 08.47).
    Yang waktunya sudah lewat tapi belum berbunyi tidak dibuang saat aplikasi dibuka. Karena HP yang menutup paksa
    aplikasi melupakan alarmnya, setiap aplikasi dimulai semuanya dipasang lagi sekali (`Phone.bells`).
  - Saat mengisi, halaman bisa diperbesar sampai 5× dengan dua jari dan digeser dengan satu. Menulis di baris
    yang hurufnya di bawah 14 dp membesarkan halaman ke baris itu sendiri, lalu kembali setelah selesai.
  - Baris jadwal dan tugas ditambah dengan "Tambah jadwal" dan "Tambah tugas" di bawah halaman (jadwal boleh
    kosong dulu), dan dibuang dengan ikon buang saat baris itu ditulisi; baris lain merapat. Berlaku untuk hari
    itu saja: tersimpan sebagai tanda `plan.add.*` dan `plan.off.*` di `Paper.gone` halamannya. Jam kosong yang
    ada di semua hari ditanya dulu: hari ini saja atau setiap hari (`PlanLook.hours`). Jam yang diubah dari
    barisnya membawa barisnya.
  - Tanpa kebiasaan, bagiannya hilang dari halaman; tombol "Kebiasaan" di bawah halaman tetap ada, dan yang pernah
    dihapus (atau bawaan awal) bisa dimasukkan lagi dengan sekali ketuk.
  - Susunan bawaannya: tanggal di bawah hari, suasana hati di kanannya tanpa judul, jadwal dan tugas, lalu catatan
    dan kebiasaan berdampingan (empat sebaris). `_wayOfLaying` dinaikkan kalau susunan bawaan berubah: semua
    halaman planner disusun ulang sekali. Yang dulu hanya diwarnai ikut pindah (`_broughtAlong`), yang pernah
    digeser tetap di tempatnya.
  - Suasana hati selalu lima tingkat (`DayMood`: awful, low, fine, happy, great); yang disimpan tingkatnya, bukan
    ikonnya. Rupanya satu baris per tingkat (`MoodIcon`, di aplikasi `Face`): ikon (`line/…`, `emoji/…`, atau
    id stiker), warna biasa, dan warna saat dipilih. Tanpa hari berlaku di semua halaman planner itu; dengan
    hari hanya di halaman itu. Dibuka dari titik tiga → "Suasana hati" (semua) atau "Hias halaman" → ketuk
    satu suasana hati (halaman itu; "Semua begini" untuk semua, "Polos" mengembalikan).
  - Belum ada yang dipilih: semua berwarna. Sudah: yang dipilih terisi warnanya dan sedikit lebih besar, yang lain
    abu-abu (`Sticker.pale`). Di halaman hanya letak, putaran, dan besarnya yang bisa jadi milik sendiri; warna
    dan ikon selalu dari data. Emoji digambar HP masing-masing, jadi bisa sedikit berbeda di iPhone.
  - Kebiasaan punya hal yang sama (`HabitIcon`, juga `Face`; lembarnya satu, `face_sheet.dart`): ikon, warna
    biasa, dan warna saat dicentang, di satu halaman atau di semua. Tanpa warna sendiri: garis berwarna planner,
    dan terisi penuh warna itu saat dicentang. Emoji dan stiker abu-abu sampai dicentang, lalu berwarna di atas
    lingkaran muda. Untuk semua halaman lewat "Kebiasaan" di bawah halaman (ketuk ikonnya, atau namanya);
    "Warna ini untuk semua kebiasaan" ada di bagian warnanya.
  - Kotak di depan tugas juga (`BoxIcon`, `Face`): bagian `box` (kosong) dan `tick` (sudah dicentang), untuk semua
    halaman (titik tiga → "Kotak centang", atau "Gaya planner" → "Centang") atau satu halaman ("Hias halaman" →
    ketuk kotaknya → "Ganti ikon"). Bawaan planner ditulis `box/square`, `box/round`, `tick/heart`, …: itu tetap
    bingkai dan garis yang bisa diwarnai satu-satu di halaman. Yang lain (ikon, emoji, stiker) gambar seperti
    suasana hati: di halaman hanya letak, putaran, dan besarnya. `alone`: tandanya menggantikan kotak; dua gambar
    selalu saling menggantikan (`Face.replaces`), dan penggantinya memakai nama kotaknya supaya tetap di tempat
    kotak itu. Gambar yang sama untuk keduanya abu-abu sampai dicentang. Warna yang dipilih terakhir berlaku:
    "Semua begini" pada satu kotak menghapus warna yang dipilih untuk semua, dan sebaliknya. Himpunan memakai
    rupa planner asalnya; lembar harian dan kartu Beranda ikut (`_TaskBox`). Halaman sebulan tidak punya kotak.
  - **Tanda satu tugas** (🛒, 💊, …): `PlanEntry.boxes` dan `Routine.boxes`, dengan bagian `box` dan `tick` yang sama.
    Urutannya: milik tugasnya, lalu halaman itu, lalu planner, lalu bawaan gaya. Dipilih di lembar tugas (baris "Kotak
    centang", tombol "Ikon" saat barisnya ditulisi) atau dari "Hias halaman" → ketuk kotaknya → "Ganti ikon" → "Hanya tugas
    ini" / "Semua di halaman ini". Untuk yang berulang ditanya hari ini saja atau semua harinya. Ikut ke himpunan, lembar
    harian, dan kartu Beranda. Gambar di bawah centang bawaan dipucatkan supaya centangnya terlihat. "Polos" pada satu
    kotak membuangnya; "Polos" untuk sehalaman tidak, karena itu data tugasnya.
  - **Warna bebas** ("Gaya planner" → "Warna"): warna utama dan kertas apa pun, dari deretan atau dicampur sendiri dengan
    halaman contohnya tetap terlihat. Warna labelnya diturunkan (`softOf`), washi-nya yang warnanya terdekat (`rollFor`).
    Tulisan, garis, dan warna planner menyesuaikan kertasnya (`inkOn`, `seenOn`) sampai terbaca; paduan bawaan tidak
    berubah. Halaman yang kertasnya diganti sendiri juga begitu.
    - Yang hanya digeser atau diputar ikut warna baru, yang diwarnai sendiri tetap. Untuk itu halaman dan halaman contoh yang
      punya sesuatu milik sendiri menyimpan warna yang dipakainya: `plan.for.<kertas>.<utama>.<label>` di `Paper.gone`
      (`PlanTones`, `_toned`).
  - **Nama bagian** ("Gaya planner" → "Bagian" → "Nama bagian"): `PlanLook.names`, paling panjang 24 huruf, untuk semua
    halaman planner itu. Hanya bagian yang punya judul di halamannya (`PlanPage.headedOn`). Judul yang digeser atau
    diwarnai sendiri tetap ikut ganti nama (tanda `plan.told.<bagian>`); yang ditulisi sendiri di halamannya tetap.
  - **Tinggi baris menurut isinya** (`plan_lines.dart`): yang pendek satu baris, yang panjang sebanyak yang dibutuhkan, dan
    yang berikutnya mulai di bawahnya. Berlaku untuk jadwal dan tugas di halaman hari, minggu, dan tahun, yang diketik maupun
    ditulis, juga selama menulisnya (`PlanPage.drafting`). Kalau halaman mulai penuh: semua baris sedikit lebih rendah dulu,
    lalu baris kosong mengalah, baru hurufnya mengecil. Di minggu dan tahun kotak yang ramai meminjam tempat dari yang sepi;
    yang tetap tidak muat di sana tampil awalnya saja dengan "…". Di kotak bulan tidak ada tempat untuk itu.
  - **Tulisan tangan** (`hand.dart`, `hand_pad.dart`, `hand_sheet.dart`, `planner_ink.dart`, `planner_writing.dart`): jadwal, tugas, dan catatan bisa ditulis dengan jari
    atau pena. Goresannya disimpan di entrinya (`PlanEntry.hand`, `Routine.hand`: per baris, dalam milimeter, baris setinggi
    `Hand.high`), jadi ikut ke himpunan, daftar, kartu Beranda, PDF, dan HP lain. `text` berisi hasil bacanya, untuk pengingat,
    pencarian, dan kotak bulan yang terlalu kecil.
    - HP: ketuk baris, lalu tulis di kertas polos di dasar layar (`planner_writing.dart`), selebar layar. Lembar itu tidak
      pernah bergeser selama pena menulis; baru kalau baris terakhirnya hampir penuh dan pena berhenti, baris itu naik ke atas.
      Tidak ada garis bantu: goresan mana di baris mana, sebesar apa, dan semiring apa dicari dari tulisannya sendiri (`linesIn`
      di `hand_lines.dart`), lalu dirapikan ke baris planner. Tesnya memakai 800 lembar karangan (besar, kecil, miring, rapat,
      titik belakangan). Di halaman di atasnya semua langsung disambung jadi satu entri (`HandSheet` di `hand_sheet.dart`).
      Catatan: baris yang penuh menyambung ke bawahnya, yang pendek tetap ganti baris. Yang disimpan tetap baris planner, jadi bisa dibuka di HP
      atau tablet mana saja. Alat ada di atas lembarnya, supaya tangan tidak menyenggolnya. Di Android tepi lembar tidak
      dianggap gestur kembali (`Phone.edges`). Jari di halaman hanya menggeser dan memilih baris.
    - Tablet: pena langsung menulis di halaman, jari menggeser (bisa diganti), dan kalau rebah ada dua hari berdampingan.
      Tulisan yang sampai ke ujung baris bergeser ke kiri, dan baru dibagi ke beberapa baris setelah pena pindah. Menulis di
      beberapa baris sekaligus di tablet dikerjakan untuk rilis tablet. Dua jari selalu menggeser dan memperbesar.
    - Baris kosong dibuka dengan cara yang dipakai terakhir (`PenCase.byHand`). Tinta di atas huruf menggantikannya, dan
      sebaliknya, dengan "Batalkan". Goresan di luar baris tetap coretan (`Ink`) di halaman itu: tidak dibaca, bukan tugas.
    - Dibaca HP sendiri lewat saluran `snailog/hand` (`hand_reader.dart`): Android `HandReading.kt` (ML Kit, sekitar 20 MB per
      bahasa, diambil sekali lewat Wi-Fi, atau saat diminta), iOS `HandReading.swift` (Vision, tanpa unduhan). Bahasanya bahasa
      aplikasi. Yang belum terbaca dicoba lagi saat planner dibuka, juga yang ditulis di HP lain.
    - **Hari, angka, judul, dan bulan** ditulis sekali (`Penned`, `planner_penned.dart`) dan dipakai di semua halaman, warnanya
      mengikuti halamannya. Tanggal baru memakai tulisan tangan kalau semua katanya sudah ditulis. `PlanLook.penned` mematikannya
      untuk satu planner.
  - Kotak dan bulatan kecil di planner bisa diketuk di mana saja, tidak hanya di garis tepinya.
  - Baris yang hanya diberi warna, huruf, atau ukuran lain tetap mengikuti tempat barisnya saat jam ditambah atau
    dibuang; yang pernah digeser sendiri tetap di tempatnya. `Thing.flow` menyimpan apa yang ikut: `place`
    (letaknya) atau `all` (juga besarnya, seperti susunan di sana).
  - Beberapa benda sekaligus: pilih satu, "+ Lain", ketuk yang lain, lalu geser bersama atau "Gabung". Titik
    pegangan yang hanya diketuk meneruskan ketukannya ke benda di bawahnya. Berlaku di semua jurnal digital.
  - Semua 24 jam bisa dipilih. Di atas 16 jam, jadwal memakai seluruh sisi kiri dan bagian lain di kanan.
  - Catatan ditulis di halaman tersendiri, sampai 5000 huruf. Di planner (juga PDF dan gambar) yang tidak muat
    tampil awalnya saja dengan "…"; utuhnya ada di data, di pencarian, dan lewat "Baca catatan lengkap".
  - Ada juga di unduhan data (`planner.csv`).
- **Font** (`fonts.dart`): deretan di alat teks dan daftar "Pilih font" menampilkan tulisannya sendiri dalam tiap
  font. Setiap font ditunggu sendiri-sendiri. `fontStyle` sengaja tidak mewarisi gaya di sekitarnya: huruf aplikasi
  berasal dari paket, dan font unduhan yang ikut memakai nama paket itu tidak akan ketemu.
- **Yang baru saja terjadi** (`_offer`, `wayBack` di `editor.dart`): Batalkan/Ulangi, membuang, "Semua begini", "Polos",
  dan susunan halaman selalu disebut di baris bawah toolbar, dengan jalan kembalinya di sampingnya selama 7 detik.
  Bukan di atas kertas. Kalau ada yang berubah lagi setelahnya, tombolnya hilang.
- **Cari halaman** (`finding.dart`, `find_page.dart`): lewat tulisan di halaman, nama, tanggal, nomor, deskripsi
  kiriman, dan hashtag stiker, stempel, washi, atau kertas di atasnya. Semua kata harus ada; huruf besar dan
  aksen tidak berpengaruh. Tanpa kata: per bulan. Isi halaman dibaca sekali di isolate lain dan diingat di
  `words.json` menurut waktu ubahnya; berkas itu boleh hilang.
- Jurnal jadi PDF (`journal_pdf.dart`, `pdf_page.dart`): titik tiga di atas daftar halaman; pilih dari
  halaman berapa sampai berapa, dengan atau tanpa sampul. Dibuat di HP, tiap halaman satu JPEG 258 titik
  per inci dalam ukuran asli bukunya, warna sampai ke sudut (`flat`), ditulis langsung ke berkas. Halaman
  terakhir yang masih kosong tidak ikut. Bila ada gambar atau font yang belum sampai di HP, halamannya
  disebut dulu sebelum PDF-nya diserahkan. Satu halaman jadi gambar: titik tiga di bawah
  halaman → Bagikan → Polos.
- Layar bagikan (`share/share_page.dart`) dipakai halaman jurnal digital dan foto jurnal fisik. Sampai
  sepuluh sekaligus; nomornya urutan slide. Bentuknya Polos, Story, Post, dan Video (halaman: rekaman
  pembuatannya; jurnal fisik: hanya yang dibuat live). Halaman pribadi yang tidak ada di feed juga bisa.
  Tiap gambar dibuat satu per satu, supaya memori HP cukup. Polos dan Washi gratis, tiga bingkai lain PRO.
- Kolom hashtag (`tag_spot.dart`) ada di pembuatan stiker, stempel, kertas, dan washi; bentuknya sama
  dengan form karya (`TagStickers`). Hashtag yang pernah dipakai tinggal diketuk.
- Hashtag stiker, stempel, dan washi ada di `shelf.json` (`tags`); milik washi diawali `washi:`,
  stempel `stamp:`, dan kertas `paper:`, karena semuanya bisa punya id yang sama.

## Bawa aku kembali ke sini

Sebuah halaman kembali di tanggal yang dipilih pemiliknya, dengan pesan untuk dirinya sendiri, lalu bisa
dibalas. Semuanya gratis. `recall.dart` (tanggal), `shelf_recalls.dart` (penyimpanan dan balasan),
`recall_art.dart` (stiker siap pakai), `recall_sheet.dart`, `recall_page.dart`, `recall_chain.dart`,
`recall_list.dart` (layar), `recall_paper.dart` (jurnal fisik), `coming_back.dart` (apa yang kembali, untuk
layar di luar jurnal digital).

- **Dua cara memasang.** Dari halamannya: titik tiga, lembar Kertas, atau tahan halaman di daftar buku.
  Dari kanvas: pilih benda apa pun (juga beberapa sekaligus) lalu **Ingatkan**, atau Stiker → Pengingat
  untuk kalender, amplop, lonceng, pita, tiket, dan jam pasir. Yang bertanggal digambar HP menurut
  harinya (`recall/<nama>:<tanggal>`) dan ikut berubah bila tanggalnya diganti.
- **Lembarnya selalu bilang berapa lama lagi** (`farOff`): "4 menit lagi", "1 tahun lagi". Awalnya setahun lagi, dan
  tanggal hari ini di tahun depan terbaca seperti hari ini: pernah ada yang hanya mengganti jamnya dan
  menunggu bunyi yang baru datang setahun kemudian. Pilihan **Hari ini** ada di depan; kalau jamnya sudah
  lewat, ia pindah ke jam berikutnya.
- Jam awalnya 19.00. Sebulan setelah 31 Januari = hari terakhir Februari; 29 Februari = 28 di tahun biasa.
- Satu halaman boleh punya beberapa. Bendanya dibuang semua: pengingatnya ikut batal, dan urungkan
  mengembalikan keduanya. Salinan benda atau halaman tidak membawa pengingat.
- Di kanvas tandanya pita di baris bawah bilah atas, tidak pernah di atas halaman. Di daftar halaman, hasil pencarian,
  dan kartu jurnal fisik: pita kecil bertanggal (`RecallSign`); loncengnya berarti sudah datang dan menunggu. Planner punya lonceng sendiri, jadi
  halamannya tidak memakai ini.
- **Yang berbunyi HP sendiri** (`plan_rings.dart`), juga tanpa internet. Sepertiga tempat yang ada disisihkan
  untuk halaman yang kembali, supaya planner yang penuh tidak menggesernya. Yang masih lebih dari seminggu
  dipasang sebagai alarm biasa, bukan jam alarm: kalau tidak, ikon jam tampil di HP sampai setahun.
  Gambar kecil di notifikasinya `back_<halaman>.png`, dibuat ulang setelah halamannya berubah.
- **Di harinya** (`/canvas/back/<id>`): pesannya di atas halaman, bendanya bergoyang, lalu Tulis balasan,
  Ingatkan lagi, atau Cukup. Selama belum disentuh ia menunggu (`waiting`) di atas daftar jurnal.
- **Balasan** = halaman baru di jurnal yang sama; `PageLabel.answers` menyimpan halaman yang dibalas.
  Susunan yang sama: washi dan bingkai tetap, foto jadi kotak kosong, lainnya hilang. Halaman di tengah
  dihapus selamanya: balasannya menyambung ke halaman sebelumnya.
- **Jurnal fisik** memakai semua yang sama: `Recall` dengan halaman `made-<id item>` (`OnPaper`), nama dan harinya di
  `PageLabel`, jadi tanpa tabel baru, ikut ke HP lain, dan jalan tanpa internet. Dari bilah atas jurnalnya
  (titik = sudah dipasang), dari langkah Tentang, juga untuk draf dan sesi live. Di harinya foto-fotonya yang
  tampil; Tulis balasan membuka formulir jurnal fisik baru (`/items/new/creation?answers=<id>`), dan setelah
  tersimpan keduanya berdampingan. Foto sampulnya jadi gambar notifikasi, kecuali yang sensitif.
- Di server tabel `Recall`, dan `Label.answers`. Pesannya tidak pernah ikut ke halaman publik.

## Di server

| Tabel | Isinya |
|---|---|
| `Book`, `Page` | buku dan sampulnya; halaman, urutannya, kertasnya. Hiasan sampul = halaman `front_<buku>` |
| `Thing` | satu baris per benda di halaman: washi, stiker, foto, gambar, bentuk, teks |
| `Lettering`, `Stroke` | gaya sebuah teks; tiap goresan pena (titik-titiknya satu daftar) |
| `Sticker`, `Stamp`, `Washi`, `Paper`, `Layout`, `Palette`, `Tagging`, `RollUse` | koleksi buatan sendiri |
| `Picture` | file gambar: HP → R2 langsung, tanpa lewat VPS, tanpa data lokasi |
| `Post` | siapa yang bisa melihat halaman, deskripsi dan hashtagnya, dan `Item`-nya di feed |
| `Label` | nama halaman, tanggalnya, penandanya, dan halaman yang dibalasnya (`key` = halaman) |
| `Recall` | hari sebuah halaman kembali, jamnya, bendanya, dan pesannya |
| `Shelf` | nomor perubahan terakhir pemiliknya (`revision`) |

- Setiap baris dikenal lewat id dari app (`key`). App bertanya "apa yang berubah sejak nomor N"
  (`GET journal/changes/`), lalu mengirim perubahannya sendiri. Dari halaman hanya benda yang berubah
  yang dikirim (`PUT journal/pages/<id>/`).
- Berubah di dua HP: digabung per benda (`merge.dart`). Benda yang sama diubah di keduanya: HP yang
  menggabungkan yang menang. Halaman yang dihapus selamanya tetap hilang; yang
  dibuang ada di tempat sampah (`Book.thrown_at`, `thrown_from`, `thrown_place`).
- Halaman yang sedang dibuka tidak diubah dari luar; digabung setelah ditinggalkan.
- **Gambar tidak pernah berganti di bawah nama yang sama.** Kertas dari foto yang dipotong atau diatur ulang
  mendapat gambar bernama baru (`PhotoPaper.picture`), jadi server dan HP lain mengambilnya. Yang dulu
  telanjur diubah diperbaiki sekali saat app dibuka (`JournalKeeper._heal`).
- **Banyak sekaligus**: halaman diambil 20 per permintaan (`GET journal/pages/?keys=`), gambar diunggah 8 per
  permintaan. HP baru hanya mengambil gambar koleksi dan 60 halaman terakhir; gambar halaman lain datang saat
  halamannya dibuka (`Shelf.onMissing`). Halaman yang belum sampai ada di `Shelf.coming`: tampak menunggu,
  tidak dianggap kosong.
- `shown.json` = isi tiap kiriman saat gambarnya terakhir dibuat, supaya hanya yang berubah dibuat lagi.
  Nama lama gambar kiriman dihapus di server setelah beberapa hari (`forget_old_names`, tiap malam).
- Yang tidak dikenal (dari app yang lebih baru) disimpan di `extra` dan dikembalikan apa adanya. Jenis
  benda baru di app: naikkan `_knows` di `journal_keeper.dart`.
- `kept.json` = yang terakhir diketahui ada di server. `shelf.json` rusak: jurnal diambil lagi dari
  server, tidak dianggap dihapus.
- Hapus akun: semua baris dan file ikut hilang, dan jurnalnya di HP juga.
- Server yang dikembalikan dari cadangan: HP melihat nomor perubahannya mundur, lalu mengirim jurnalnya lagi.
- Tes ke server asli: `flutter test test/journal_keeper_test.dart --dart-define=JOURNAL_SERVER=<alamat>
  --dart-define=JOURNAL_TOKENS=<file, satu token per baris>`. Pakai database tersendiri.

## Ke feed

Jurnal digital berdiri sendiri, terpisah dari Karyaku, tetapi bisa masuk feed.

- **Siapa yang melihat** dipilih saat halaman baru dimulai, dari daftar halaman maupun dari tombol `+`
  di halaman terakhir: lima pilihan yang sama dengan jurnal fisik, termasuk orang pilihan dan pengikut
  ([people.md](people.md)). Tandanya ada di bawah tiap halaman: pilihannya, atau Draf (untuk orang lain, belum
  ditampilkan). Di halaman yang terbuka, ikonnya ada di sebelah nomornya.
- Keluar dari halaman untuk orang lain yang belum tampil: satu lembar berisi deskripsi singkat dan hashtag, lalu
  **Tampilkan sekarang** atau **Nanti saja**. Tidak ada isian lain dan tidak ada foto tambahan.
- Perubahan di halaman yang sudah tampil ikut tampil sendiri begitu halamannya ditinggalkan (`showing.dart`:
  gambar `shown_<halaman>_<isi>` dan versi kecilnya, dibuat hanya kalau isinya berubah).
- Titik tiga: lihat di feed, ubah deskripsi dan hashtag, ganti siapa yang melihat, pindahkan, salin, buang.
  Jadi privat atau dibuang: tidak terlihat lagi, love-nya tersimpan. Dihapus selamanya: gambarnya ikut dihapus.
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
  dari halaman yang sudah dihapus selamanya.
- **Per halaman**: di kanvas lewat lembar Kertas, atau lewat titik tiga di daftar halaman. Di kanvas,
  mengetuk satu benda memilih semua yang sama di halaman. **Per buku**: titik tiga di atas daftar
  halaman; sampulnya ikut dihitung.
- **Statistikku**: jumlah halaman dan panjang washi untuk semua; grafik per bulan, yang paling sering
  dipakai dan warna dengan PRO. Bulannya dibaca dari id halaman, yang diawali waktu pembuatannya.

## Sebelum dirilis

- [x] **Tersimpan di server.** Lihat "Di server" di bawah.
- [x] **Foto yang sudah dilepas dari halaman** dihapus dari HP: sekali tiap aplikasi dibuka, hanya yang
      sudah ada di server, tidak dipakai di mana pun, dan lebih tua dari sehari (`JournalKeeper._clear`).
- [x] **"Yang baru"** muncul sekali untuk pengguna lama setelah pembaruan (`features/news/whats_new.dart`).
      Kabar berikutnya: naikkan `News.latest` dan ganti isinya.
- [x] **Teks, gambar, dan catatan rilis Google Play** di `store/google-play`; dipasang bersama versinya.
- [x] Versi 1.2.1 dicoba membaca jawaban server yang sekarang: tetap jalan.
- [x] Kertas dari foto yang **diubah** setelah tersimpan: gambar barunya terkirim ke server dan HP lain.
- [ ] Diuji di iPhone sungguhan; pemotongnya baru dicoba di Mac.
- [ ] Terjemahan selain Indonesia ditulis mesin dan belum dibaca penutur aslinya.
- [ ] `PRIVACY_OUT = True` tepat sebelum versinya dikirim untuk review, dan `DIGITAL_OUT = True` saat terbit (lihat "Teks di
      situs" dan [urutannya](../store/google-play/listing.md#untuk-130)).
- [x] `JOURNAL_CANVAS=true` di build toko (`make release-android`), tanpa `CANVAS_TIMINGS`.

### Teks di situs

Halaman depan, bantuan, panduan, dan kebijakan privasi sudah memuat jurnal digital, tetapi baru tampil
setelah `DIGITAL_OUT = True` di `backend/apps/core/legal.py`. Nyalakan saat versinya terbit, ubah juga
`UPDATED`, lalu `make site`, deploy server, dan `make site-deploy`. Melihatnya lebih dulu:
`make site-soon`. Halaman privasi punya sakelar sendiri, `PRIVACY_OUT`: ia mendahului yang lain, karena Google
membacanya saat menilai versinya. Gambar layarnya dari
`tool/site_shots.dart`.

## Profil di web

- Memakai bahasa browser (`Accept-Language`, 13 bahasa), diteruskan oleh `site/worker.js`; nama washi dan
  kertas bawaan per bahasa ada di `looks.json`.
- `snailog.com/journal/@nama` meniru profil di aplikasi (`apps/feed/web.py`): tab Jurnal fisik, Jurnal
  digital, Buatan sendiri, dan Laci, dengan filter dan halaman. Isi yang ditandai sensitif tidak tampil.
- Washi buatan sendiri digambar server sebagai SVG (`apps/journal/drawn.py`). Kalau `paintPrint` di
  aplikasi berubah, ubah keduanya.
- Washi, kertas, dan stiker bawaan digambar aplikasi ke `site/static/looks/` dan `apps/feed/looks.json`:
  jalankan `make web-looks` setelah menambah pack, lalu `make site-deploy`.

## Nama menu: Jurnal fisik

Menu, judul, tab profil, saringan, dan badge yang dulu bernama "Karya" (Creations) sekarang
"Jurnal fisik" (Paper journal), pasangan "Jurnal digital". "Karya" masih dipakai sebagai kata
biasa untuk hasil buatan, misalnya "49 karya". Panduan di situs berganti bersama
`DIGITAL_OUT`.

## Lama pengerjaan

- Dihitung dari rekaman, jadi halaman yang sudah direkam ikut punya durasi: dari perubahan pertama
  sampai yang terakhir. Jeda dihitung paling lama satu menit, goresan panjang dihitung penuh. Hanya
  melihat halaman tidak dihitung.
- Aplikasi dan server menghitung dengan cara yang sama: `Recorder._count` dan `recordings.seconds_in`;
  ubah keduanya bersamaan. Saat halaman ditutup, `end` ditulis di rekaman supaya detik terakhir ikut.
- `times.json` menyimpan detik per potongan rekaman; yang dibuat di HP lain datang dari `journal/times/`.
- Terlihat di baris tipis di bawah bilah atas saat dihias (jam kecil), di menu titik tiga, di atas daftar halaman (total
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
- Yang dipakai (per halaman dan per buku) juga dibagi: beberapa baris per jenis, sisanya di "Lainnya".
- Diuji dengan ratusan isi di `test/hundreds_test.dart` dan `test/made_test.dart`, dan halaman yang penuh
  goresan di `test/heavy_page_test.dart`.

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
