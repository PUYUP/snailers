# Rekaman suara

Suara selama menjurnal, dari awal sampai selesai: di jurnal digital dan saat live jurnal fisik. Kode app di
`features/sound/`. Rekamannya utuh, tidak ada klip pendek yang dipilih dengan mengetuk.

## Merekam

- Tombol cangkang: di panggung live (`StageRecordButton`) dan di atas alat kanvas (`TableRecordButton`).
  Diketuk saat merekam, panelnya terbuka (`sound_panel.dart`): jeda, lanjut, selesai.
- Satu mikrofon, jadi satu perekam (`SoundRecorder`). Pindah layar tidak menghentikannya: pil cangkang
  melayang di layar lain (`recording_elsewhere.dart`). Keluar dari kanvas, live selesai, atau keluar dari akun
  menghentikannya dan menyimpan.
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

## Diuji

`sound_test.dart` (potongan, file, perekam, waktu), `sound_pages_test.dart` (layar), `sound_canvas_test.dart` (kanvas).
Mikrofon dan pemutar palsu ada di `test/support/fake_sound.dart`.
