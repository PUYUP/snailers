# Rekaman video jurnal fisik

Merekam video saat live, sebagai ganti foto otomatis. Kode app di `features/video/`. **Masih uji coba:** hanya muncul kalau app
dibuat dengan `--dart-define=VIDEO_TRIAL=true` (`videoIsThereProvider`).

- Panel kamera: **Foto | Video**, bisa diganti kapan saja asal tidak sedang merekam. Selama video tidak ada foto otomatis.
- Satu kamera untuk seluruh panggung (`stage_camera.dart`): terbuka selama panel kamera terlihat **atau** video merekam, jadi
  Teks dan Material bisa dibuka tanpa memutus rekaman.
- Rekaman terdiri dari potongan (`VideoPiece`): baru setiap 5 menit, setelah dijeda, dan saat suaranya dinyalakan atau
  dimatikan. Tiap potongan tahu jam mulainya sendiri, dan yang rusak tidak merusak yang lain.
- Suaranya suara video itu sendiri. Rekaman siput menunggu (`SoundRecorder.makeWay`) dan lanjut sendiri setelah video
  selesai. Kalau HP kedua yang mendengar, videonya bisu dan HP kedua jalan terus.
- Dijeda sendiri, dengan alasannya, saat pindah aplikasi, layar mati, sisa penyimpanan di bawah 500 MB, atau HP terlalu panas
  (`Phone.state()`: `heat` 3 ke atas). Meninggalkan halaman live mengakhirinya. Yang sudah terekam selalu tersimpan.
- Tersimpan di `videos/<akun>/`: `<id>.mp4` dan `<id>.json`. 720p, 850 kbps, sekitar 400 MB per jam.
- **Ditemukan di tempatnya** (`video_list.dart`): petak Video di "Sesi ini", bar "terakhir ditambahkan", dan tombol di halaman
  karya yang sudah selesai. Satu kali merekam (`VideoTake`) tampil sebagai satu video, berapa pun potongannya, dan diputar
  sebagai satu (`video_watch_page.dart`). Gambar kecilnya diambil dari videonya (`Footage.kt`, `Footage.swift`) dan disimpan
  sebagai `<id>.jpg`.
- Uji coba: suhu, baterai, dan sisa ruang ditulis tiap 10 detik ke `Android/data/com.snailog.journal/files/video-trial.csv`.
