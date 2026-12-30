# Rekaman suara

Suara selama menjurnal, dari awal sampai selesai: di jurnal digital dan saat live jurnal fisik. Kode app di
`features/sound/`. Rekamannya utuh, tidak ada klip pendek yang dipilih dengan mengetuk.

## Merekam

- Tombol cangkang: di panggung live (`StageRecordButton`) dan di baris tipis di bawah bilah atas
  kanvas (`TableRecordButton`, "Rekam suara").
  Diketuk saat merekam, panelnya terbuka (`sound_panel.dart`): jeda, lanjut, selesai.
- Yang sudah punya rekaman menampilkan lamanya di tombol itu (▶ 0:42) menggantikan "Rekam". Diketuk, panel yang sama
  memutarnya dan menawarkan "Lanjut rekam"; hitungannya meneruskan yang sudah ada (`SoundNow.before`), dan
  semuanya diputar sebagai satu. Setelah berhenti, panel tetap terbuka di keadaan itu.
- Satu mikrofon, jadi satu perekam (`SoundRecorder`). Keluar dari halaman live atau kanvas, live selesai, atau keluar
  dari akun menghentikan dan menyimpannya; yang kembali mengetuk rekam lagi. Layar mati atau pindah ke aplikasi lain
  tidak menghentikannya.
- Di kanvas, setiap halaman punya suaranya sendiri: membalik halaman memulai potongan baru tanpa jeda.
- Mendikte catatan (mode Text di live) meminjam mikrofon; setelah itu perekam kembali sendiri.
- AAC-LC 32 kHz mono, 32 kbps (`SOUND_KBPS`), kira-kira 14 MB per jam. Aliran suaranya dipotong per frame
  (`aac.dart`) dan ditulis ke file selama merekam, jadi app yang mati mendadak hanya kehilangan detik terakhir.
  Setelah selesai, isinya dibungkus jadi `.m4a` di HP, tanpa disandikan ulang.
- Bila suara tidak masuk lebih dari 1,5 detik (telepon, app lain), rekaman lanjut di potongan baru
  dengan jam mulainya sendiri, supaya yang sesudahnya tidak terdengar terlalu awal.
- Android: layanan latar depan jenis `microphone` (`Recording.kt`), dengan pemberitahuan selama merekam. iOS:
  `UIBackgroundModes` audio (`Recording.swift`), sudah ditulis dan belum pernah dijalankan.

## Disimpan

- Rekaman utuhnya di HP: `sounds/<akun>/` di folder app, satu `.json` dan satu `.m4a` per potongan
  (`sound_store.dart`). Tidak ikut pencadangan Android. Dengan PRO + Rekaman ada juga [di cloud](#di-cloud).
- Hapus akun menghapus filenya juga. Keluar dari akun tidak: rekamannya ada lagi saat masuk kembali.
- **Di jurnalnya sendiri.** Rekaman selalu terlihat di tempat ia dibuat, lamanya di tombol, dan mengetuknya membuka panel
  yang sama (`sound_panel.dart`): putar, tonton dengan suaranya, siapa yang mendengar, cloud, simpan file, hapus.
  - Karya live yang selesai: "12:00 Rekaman" di panggung, untuk pemiliknya.
  - Jurnal digital: tanda cangkang di halaman yang direkam, "Rekaman · 3:28" di pilihan halamannya, dan
    "Rekaman suara · 12" di atas daftar halaman. Yang terakhir membuka daftar rekaman jurnal itu saja
    (`SoundsPage(within:)`), dengan nomor halaman yang sekarang.
  - Halaman sendiri di feed: "Rekaman · 12:00" (`recordedPagesProvider` mencari halamannya di HP).
- Semuanya sekaligus di Profil → "Rekaman suara" (`sounds_page.dart`), dengan cari dan saringan.
- Pilihan untuk satu rekaman ada di satu tempat (`sound_menu.dart`), dipakai daftar dan panel.

## Memutar lagi

- Suara yang memimpin, gambar mengikuti (`replay.dart`): waktunya waktu asli. `Course` menghubungkan jam suara
  dengan jam foto, catatan, dan goresan. Yang terjadi tanpa rekaman (dijeda, sebelum merekam) tetap terlihat, tapi
  waktu tunggunya dipotong jadi paling lama 0,7 detik.
- 0,25× sampai 8×. Suara ikut melambat dan mempercepat dengan nada yang sama; yang terlalu lambat atau terlalu cepat untuk
  didengar tampil tanpa suara, dan layarnya mengatakan itu.
- Halaman digital: "Tonton" memakai suaranya bila ada (`HeardPage`). Langkahnya dari rekaman goresan, paling banyak 12.
  Karya live: "Tonton dengan suaranya" di panel rekamannya; yang dibagikan orang lain langsung "Putar dengan suara".
- Rekaman tidak pernah terdengar oleh penonton selama live.

## Dibagikan

Yang tidak memilih apa-apa tidak membagikan apa-apa. Kode app di `features/sound/share/`, server di
`apps/sound/shares.py`.

- **Memilih.** Setelah sesi selesai, dari panel rekaman, atau dari daftar rekaman: "Siapa yang bisa mendengar?"
  (`who_hears.dart`). "Cuplikan tiap langkah" membuka "Pilih cuplikan" (`excerpts_page.dart`).
- **Cuplikan** paling lama 15 detik di sekitar tiap langkah (`excerpts.dart`): untuk live 10 detik sebelum foto sampai 5 detik
  sesudahnya, untuk halaman digital 2 detik sebelum sampai 13 detik sesudah goresan. Yang bertumpuk jadi satu. Awalnya
  dipilih 8 untuk setiap jam rekaman, tersebar dari awal sampai akhir; paling banyak 60 atau 16 menit.
  Yang langkahnya tidak diketahui mendapat 6 yang tersebar rata.
- **Dikirim.** Cuplikan dipotong di HP dan digabung jadi satu `.m4a`, tanpa disandikan ulang, lalu langsung ke R2
  (`sharing.dart`). Pilihannya disimpan dulu di `sounds/<akun>/shares/`, jadi tanpa internet pun jadi, dan ikut
  dihitung di "Tanpa internet". Halaman yang belum ada di feed menunggu (server menjawab 404); setelah ada, dicoba lagi.
- **Didengar.** `GET /sound/heard/<karya>/` memberi bagian-bagian beserta jamnya, untuk siapa pun yang boleh membuka
  karyanya. Di panggung: "Dengar langkah ini", lalu cuplikan berikutnya tanpa jeda, dan fotonya ikut. Di halaman
  digital: "Dengar saat dibuat" (`heard_making.dart`), dengan goresannya bila pemiliknya mengizinkan. Kartu di feed
  menulis "Ada suaranya" (`has_sound`). Tidak ada yang berbunyi sendiri.
- **Jatah.** Tanpa PRO dua karya sebulan (`FREE_SOUNDS`); mengubah yang sudah dibagikan, atau halaman lain di kiriman yang sama,
  tidak dihitung lagi. Habis: 402 `sounds_used_up`.
- **Ditarik.** "Hanya saya", atau menghapus rekamannya, menghapus cuplikan dari server beserta berkasnya. Begitu juga
  bila halaman, karya, atau akunnya dihapus. Yang dibagikan dari HP lama tetap bisa dihentikan dari daftar.
- Cuplikannya ikut di unduhan data ("sounds") dan bisa didengar di admin untuk memeriksa laporan.

## Di cloud

Rekaman utuh di R2, untuk PRO + Rekaman ([hak dan harga](pro.md#pro--rekaman)). Kode app di `features/sound/cloud/`, server
di `apps/sound/cloud.py`.

- **Sendiri.** "Simpan setiap rekaman di cloud juga" menyala dari awal (sakelarnya di kartu jam, di daftar rekaman).
  Dimatikan, hanya yang dipilih yang dikirim. Yang dikeluarkan dari cloud tidak dikirim lagi dengan sendirinya
  (`CloudPlace.never`).
- **Dikirim** apa adanya, langsung ke R2: `POST /sound/cloud/` memberi alamat, `POST /sound/cloud/claim/` memindahkannya ke
  `sound/kept/`. Yang belum terkirim ikut dihitung di "Tanpa internet".
- **Batas** 500 jam (`SOUND_HOURS`), dihitung dari lamanya. Penuh: 409 `cloud_full`; tanpa haknya: 402
  `sound_plan_needed`. Rekamannya tetap ada di HP.
- **Di HP lain** muncul di daftar yang sama dan diputar langsung dari cloud; "Simpan di HP ini juga" mengunduhnya.
  Menghapus: dari HP ini saja, dari cloud saja, atau dari keduanya.
- **Satu potongan** bisa dihapus dari daftar Suara di "Sesi ini" (`sound_list.dart`): `DELETE /sound/cloud/<jenis>/<id>/?piece=`.
  Tanpa koneksi ia menunggu (`CloudNow.gonePieces`). Sesi utuh yang dibagikan terdengar tanpa potongan itu; cuplikan ditarik.
- **Sesi utuh untuk didengar orang lain** (`share_full`): menunjuk ke rekaman yang sudah ada di cloud, tanpa salinan
  kedua. Yang direkam setelahnya tidak ikut. Dikeluarkan dari cloud, orang lain juga tidak bisa mendengarnya lagi.
- **Langganan berakhir:** tidak ada yang bisa ditambah, dan tidak ada yang hilang. Yang di cloud tetap bisa diputar,
  diunduh, dan dihapus.
- Di unduhan data hanya daftarnya ("recordings"); suaranya diunduh dari app, karena bisa sampai 7 GB.
- Yang sudah 30 hari pindah ke kelas penyimpanan yang lebih murah
  ([aturan R2](deployment.md#photos-cloudflare-r2)).

## Dua HP

Satu HP untuk gambar (HP utama), satu lagi di dekat kertas sebagai mikrofon, dengan akun yang sama. Kode app di
`features/sound/two/`, server di `apps/sound`.

- **Bertemu.** Panel rekaman → "Pakai 2 HP" → "HP kedua" membuka *ruang* (`far_phone.dart`). Ruang hanya ada di
  cache Redis dan tertutup 100 detik setelah kabar terakhir (`room.py`). HP lain diberi tahu lewat push
  (`ask_other_phones`), dan menanyakan `GET /sound/room/` setiap kali snailog dibuka (`second_phone.dart`). Setelah satu HP
  setuju, yang lain tidak ditanya lagi.
- **Berbicara.** Keduanya memegang WebSocket `/ws/sound/` (`consumers.py`, `room_line.dart`). Kabar (menit,
  gelombang, baterai) diteruskan apa adanya dan tidak disimpan. Keinginan HP utama (`go`, `pause`, `stop`) diingat
  server 3 hari, jadi HP kedua yang sempat putus tetap mendengarnya.
- **Jam.** Masing-masing mengukur selisih jamnya dengan server (lima kali bolak-balik, yang tercepat dipakai).
  HP kedua mencatat waktu menurut jam HP utama.
- **Memotong.** HP kedua hanya merekam, juga tanpa internet. HP utama mencatat kapan halaman apa yang terbuka dan
  kapan dijeda (`room_log.dart`), lalu memotong rekamannya setelah sampai. Yang dijeda di HP utama tidak pernah disimpan,
  walaupun HP kedua terlambat mendengarnya.
- **Pindah.** Setelah selesai, HP kedua mengirim berkasnya langsung ke R2 (`passing.dart`, `handovers.py`), HP utama
  mengunduhnya (`arrivals.dart`) dan memberi tahu server; berkasnya lalu dihapus dari R2 dan dari HP kedua.
  Yang belum terkirim ikut dihitung di "Tanpa internet".
- Yang tidak diambil selama 30 hari dihapus dari R2 (`forget_handovers`) dan menjadi milik HP kedua.

## Diuji

`sound_test.dart` (potongan, file, perekam, waktu), `sound_pages_test.dart` (layar), `sound_canvas_test.dart` (kanvas),
`two_phones_test.dart` dan `two_phones_pages_test.dart` (dua HP dengan server tiruan), `sound_share_test.dart` dan
`sound_share_pages_test.dart` (cuplikan), `sound_cloud_test.dart` (cloud). Server: `tests/test_sound.py`,
`tests/test_sound_shares.py`, dan `tests/test_sound_cloud.py`.
Mikrofon dan pemutar palsu ada di `test/support/fake_sound.dart`.
