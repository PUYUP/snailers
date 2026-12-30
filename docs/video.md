# Rekaman video jurnal fisik

Merekam video saat live, sebagai ganti foto otomatis. Kode app di `features/video/`. **Masih uji coba:** hanya muncul kalau app
dibuat dengan `--dart-define=VIDEO_TRIAL=true` (`videoIsThereProvider`).

- Panel kamera: **Foto | Video**, bisa diganti kapan saja asal tidak sedang merekam. Selama video tidak ada foto otomatis.
- Satu kamera untuk seluruh panggung (`stage_camera.dart`): terbuka selama panel kamera terlihat **atau** video merekam, jadi
  Teks dan Material bisa dibuka tanpa memutus rekaman.
- Rekaman terdiri dari potongan (`VideoPiece`): baru setiap 5 menit, setelah dijeda, dan saat suaranya dinyalakan atau
  dimatikan. Tiap potongan tahu jam mulainya sendiri, dan yang rusak tidak merusak yang lain.
- Suaranya suara video itu sendiri. **Suara atau video, tidak pernah dua-duanya di satu HP**: selama siput merekam atau dijeda
  (`soundHereProvider`) pilihan Foto | Video hilang dan kameranya untuk foto; selama video direkam tombol siput
  redup, dan sentuhannya memberi tahu kenapa. Kalau HP kedua yang mendengar, videonya bisu dan HP kedua jalan terus.
- Dijeda sendiri, dengan alasannya, saat pindah aplikasi, layar mati, sisa penyimpanan di bawah 500 MB, atau HP terlalu panas
  (`Phone.state()`: `heat` 3 ke atas, atau baterai 52 °C; mulai lagi baru bisa di bawah 50 °C). Dari 48 °C ada tombol kecil
  di kanan bawah yang bergetar sesekali (`phone_warmth.dart`); sentuhannya membuka suhu, baterai, sisa ruang, dan sarannya. HP uji tetap melapor `heat` 0 di 49 °C, jadi suhu baterainya dibaca sendiri; iOS tidak
  memberi suhu baterai, di sana hanya `heat`. Tombolnya 44, sebesar tombol lain di panggung, dengan derajatnya. Setiap pemberitahuan terlalu panas
  menyebut suhunya sekarang dan mulai berapa derajat bisa lanjut; selama dijeda suhunya dibaca lagi tiap 5 detik.
- Selama video direkam pilihan Foto | Video hilang, supaya hanya tombol jeda dan berhenti yang tersisa. Siput yang merekam menjadi
  tombol berhenti: kotak merah di lingkaran putih yang berdetak, dengan petunjuk sampai panelnya pernah dibuka saat merekam (`sound.stop.known`).
- Meninggalkan halaman live, atau memilih Finish, mengakhirinya. Yang sudah terekam selalu tersimpan.
- Tersimpan di `videos/<akun>/`: `<id>.mp4` dan `<id>.json`. **480p** (720×480), 850 kbps, sekitar
  540 MB per jam di HP uji (30 Des 2026, 193 detik: 28,9 MB; per potongan 280 sampai 640 MB per jam, ikut isi gambarnya). Android 12 ke atas menaikkan bitrate yang diminta sampai batas minimum yang ikut
  jumlah piksel (lebar × tinggi × 2,7): 720p jadi 2,49 Mbps, 1,1 GB per jam. Terlihat di `dumpsys media.metrics` sebagai
  `original.bitrate` dan `bitrate`.
- Paket `camera` punya satu setelan untuk foto dan video, jadi kameranya dibuka lagi saat berganti (`LensUse`): foto tetap
  setajam sebelumnya.
- **Momen seperti foto, catatan, dan bahan** (`LiveUpdate.video_ms`, `video_heard`, `video_going`). Satu kali merekam
  (`VideoTake`) adalah satu momen, berapa pun potongannya; id-nya id momen itu. Setelah mulai, tiap potongan, jeda, dan
  berhenti, momennya dikirim lagi dengan `client_id` yang sama (`VideoRecorder._tell` → `LiveOutbox.film`): panjangnya
  bertambah dan gambarnya diganti. Tanpa internet menunggu di antrean yang sama dengan foto, terhitung di "Tanpa internet".
- Videonya sendiri tetap di HP. Orang lain melihat gambar diamnya dengan "Sedang merekam video" selama berjalan; sesudahnya
  gambar itu foto biasa. Di HP lain milik pembuatnya: "Video ini tidak ada di HP ini".
- App mati di tengah rekaman: catatan di `VideoStore.note` membuat momennya ditutup saat sesi dibuka lagi (`tidy`), sepanjang
  yang tersimpan.
- **Memanjang di lini masa** (`live_timeline.dart` `_Band`, `lasted.dart`): foto, catatan, dan bahan adalah titik; video dan
  suara adalah pita sepanjang waktu aslinya, dengan garis tipis di bagian yang dijeda. Keduanya di satu baris
  sendiri di bawah titik-titiknya, supaya tidak tertutup; hanya dengan dua HP mereka bersamaan, lalu barisnya dibagi dua. Yang masih direkam tumbuh sendiri, juga saat HP kedua yang mendengar. Letak jedanya ada di server
  (`video_parts`: pasangan mulai dan panjang), hanya untuk pembuatnya; orang lain melihat satu titik.
- **Diputar berurutan bersama suara dan foto** (`film.dart`): video adalah `FilmPiece` di dalam `Course` yang sama. Kalau ada
  suaranya, videonya yang memimpin waktu; kalau bisu di samping suara HP kedua, suaranya yang memimpin dan videonya
  mengikuti. Sentuhan di pita memutar dari titik itu.
- **Ditemukan di tempatnya** (`video_list.dart`): petak Video di "Sesi ini" dan bar "terakhir ditambahkan"; setelah selesai di
  lini masa dan diputar di panggung yang sama (`moment_video.dart`). Gambar kecilnya diambil dari
  videonya (`Footage.kt`, `Footage.swift`) dan disimpan sebagai `<id>.jpg`.
- Uji coba: suhu, baterai, dan sisa ruang ditulis tiap 10 detik ke `Android/data/com.snailog.journal/files/video-trial.csv`.
