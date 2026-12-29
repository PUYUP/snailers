# Rekaman suara

Suara selama menjurnal, dari awal sampai selesai: di jurnal digital dan saat live jurnal fisik. Kode app di
`features/sound/`. Rekamannya utuh, tidak ada klip pendek yang dipilih dengan mengetuk.

## Merekam

- Tombol cangkang: di panggung live (`StageRecordButton`) dan di atas alat kanvas (`TableRecordButton`).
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

- Di HP ini saja: `sounds/<akun>/` di folder app, satu `.json` dan satu `.m4a` per potongan
  (`sound_store.dart`). Tidak ikut pencadangan Android maupun ekspor data.
- Hapus akun menghapus filenya juga. Keluar dari akun tidak: rekamannya ada lagi saat masuk kembali.
- Daftarnya di Profil → "Rekaman suara" (`sounds_page.dart`), dengan cari dan saringan; dari sana bisa
  diputar, disimpan sebagai file, atau dihapus.

## Memutar lagi

- Suara yang memimpin, gambar mengikuti (`replay.dart`): waktunya waktu asli. `Course` menghubungkan jam suara
  dengan jam foto, catatan, dan goresan. Yang terjadi tanpa rekaman (dijeda, sebelum merekam) tetap terlihat, tapi
  waktu tunggunya dipotong jadi paling lama 0,7 detik.
- 0,25× sampai 8×. Suara ikut melambat dan mempercepat dengan nada yang sama; yang terlalu lambat atau terlalu cepat untuk
  didengar tampil tanpa suara, dan layarnya mengatakan itu.
- Halaman digital: "Tonton" memakai suaranya bila ada (`HeardPage`). Langkahnya dari rekaman goresan, paling banyak 12.
  Karya live: tombol "Putar dengan suara" di halaman karya.
- Rekaman tidak pernah terdengar oleh penonton selama live.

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
`two_phones_test.dart` dan `two_phones_pages_test.dart` (dua HP dengan server tiruan). Server: `tests/test_sound.py`.
Mikrofon dan pemutar palsu ada di `test/support/fake_sound.dart`.
