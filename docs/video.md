# Rekaman video jurnal fisik

Merekam video saat live, sebagai ganti foto otomatis. Kode app di `features/video/`. Ada di app Android dan iOS mulai 1.3.0,
tidak di web (`videoIsThereProvider`).

- Panel kamera: **Foto | Video**, bisa diganti kapan saja asal tidak sedang merekam. Selama video tidak ada foto otomatis.
- Satu kamera untuk seluruh panggung (`stage_camera.dart`): terbuka selama panel kamera terlihat **atau** video merekam, jadi
  Teks dan Material bisa dibuka tanpa memutus rekaman.
- Rekaman terdiri dari potongan (`VideoPiece`): baru setiap 5 menit, setelah dijeda, dan saat suaranya dinyalakan atau
  dimatikan. Tiap potongan tahu jam mulainya sendiri, dan yang rusak tidak merusak yang lain.
- Suaranya suara video itu sendiri. **Suara atau video, tidak pernah dua-duanya di satu HP**: selama siput merekam atau dijeda
  (`soundHereProvider`) pilihan Foto | Video hilang dan kameranya untuk foto; selama video direkam tombol siput
  redup, dan sentuhannya memberi tahu kenapa. Kalau HP kedua yang mendengar, videonya bisu dan HP kedua jalan terus.
- Dijeda sendiri, dengan alasannya, saat pindah aplikasi, layar mati, sisa penyimpanan di bawah 500 MB, atau HP terlalu panas
  (`Phone.state()`: `heat` 4 ke atas, atau baterai 55 °C; mulai lagi baru bisa di bawah 53 °C). Dari 52 °C, atau `heat` 3, ada
  tombol kecil di kanan bawah yang bergetar sesekali (`phone_warmth.dart`); sentuhannya membuka suhu, baterai, sisa ruang, dan
  sarannya. HP uji tetap melapor `heat` 0 di 49 °C, jadi suhu baterainya dibaca sendiri; iOS tidak memberi suhu baterai, di sana
  hanya `heat`. Batasnya tadinya 48 dan 52: terlalu mepet, karena merekam lama suhu normalnya memang 48 °C (1 Jan 2027: dari 41 ke 48 °C
  dalam 17 menit tanpa charger, `heat` tetap 0, 4 potongan dengan jarak 1 sampai 2 detik).
  Baterai HP tahan sampai sekitar 60 °C selama dipakai; `heat` 3 hanya berarti HP memperlambat diri, 4 berarti usahanya habis. Tombolnya 44, sebesar tombol lain di panggung, dengan derajatnya. Setiap pemberitahuan terlalu panas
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
- Videonya sendiri tetap di HP (dan, dengan PRO + Rekaman, di cloud). Orang lain melihat gambar diamnya dengan "Sedang merekam video" selama berjalan; sesudahnya
  gambar itu foto biasa. Di HP lain milik pembuatnya: "Video ini tidak ada di HP ini".
- App mati di tengah rekaman: catatan di `VideoStore.note` membuat momennya ditutup saat sesi dibuka lagi (`tidy`), sepanjang
  yang tersimpan.
- **Memanjang di lini masa** (`live_timeline.dart` `_Band`, `lasted.dart`): foto, catatan, dan bahan adalah titik; video dan
  suara adalah pita sepanjang waktu aslinya, dengan garis tipis di bagian yang dijeda. Keduanya di satu baris
  sendiri di bawah titik-titiknya, supaya tidak tertutup; hanya dengan dua HP mereka bersamaan, lalu barisnya dibagi dua. Yang masih direkam tumbuh sendiri, juga saat HP kedua yang mendengar, dengan lamanya di ujungnya ([garis waktu yang berjalan](feed-and-live.md#layar-live-app)). Letak jedanya ada di server
  (`video_parts`: pasangan mulai dan panjang), hanya untuk pembuatnya; orang lain melihat satu titik.
- **Diputar berurutan bersama suara dan foto** (`film.dart`): video adalah `FilmPiece` di dalam `Course` yang sama. Kalau ada
  suaranya, videonya yang memimpin waktu; kalau bisu di samping suara HP kedua, suaranya yang memimpin dan videonya
  mengikuti. Sentuhan di pita memutar dari titik itu.
- **Ditemukan di tempatnya** (`video_list.dart`): petak Video di "Sesi ini" dan bar "terakhir ditambahkan"; setelah selesai di
  lini masa dan diputar di panggung yang sama (`moment_video.dart`). Gambar kecilnya diambil dari
  videonya (`Footage.kt`, `Footage.swift`) dan disimpan sebagai `<id>.jpg`.
- **Semua video** (`videos_page.dart`, Profil → Video kamu): dicari dari judul atau tanggal, disaring menurut tempatnya. Yang bisa
  dilakukan dengan satu video sama di semua tempat (`video_menu.dart`).
- **Sampul dari video** (`video_cover_page.dart`), setelah creation terbit: pembuatnya menggeser ke detik yang diinginkan. Gambarnya
  diambil tepat di situ (`Footage.still(exact: true)`), disimpan sebagai `<take>-cover.jpg`, dan dikirim lewat
  `POST /live/{id}/cover/ {moment, photo}`. Server mengganti sampul creation dan gambar momennya. Tanpa internet ia menunggu di antrean
  `errand` (`ErrandKind.cover`), dan gambarnya sudah terlihat di HP itu (`chosenCoverProvider`).
- **Ke galeri sebagai satu mp4** (`Joining.kt`, `Footage.swift`): potongannya disambung apa adanya, tanpa dikodekan ulang, jadi secepat
  menyalin dan setajam aslinya. Android 10 ke atas menulis langsung ke `Movies/snailog`; di bawahnya filenya dibagikan.
  Potongan tanpa suara diberi hening, supaya suara potongan lain tetap pas. Butuh ruang sebesar videonya ditambah 200 MB, dan bisa
  dibatalkan. Yang hanya ada di cloud diambil dulu. Diuji di HP uji dengan tiga potongan buatan (dengan suara, bisu, dengan suara):
  tidak ada gambar atau suara yang hilang.

## Cloud (PRO + Rekaman)

Sama caranya dengan suara ([sound.md](sound.md)), kode di `cloud/video_cloud.dart` dan server `apps/video`:

- Sampai **100 jam** (`plans.VIDEO_HOURS`), hanya untuk pembuatnya. Tiap potongan satu berkas di `video/kept/`, dikirim app langsung ke
  R2 dengan alamat bertanda tangan. Setelah gagal di tengah, hanya potongan yang belum sampai yang dikirim lagi.
- Semua video ikut dengan sendirinya (bisa dimatikan), **hanya lewat Wi-Fi** (bisa diubah). Selama merekam pengiriman menunggu,
  supaya HP tidak tambah panas. Selama app terbuka ia melihat lagi tiap 2 menit apakah Wi-Fi sudah ada.
- `VideoHold` mengatakan apa yang ditunggu: Wi-Fi, selesai merekam, internet, ruang, atau langganan. Yang menunggu terhitung di "Tanpa
  internet".
- Di HP lain videonya langsung terlihat, bisa ditonton dari cloud, atau disimpan di HP itu juga. "Kosongkan … di HP ini" melepas yang sudah
  ada di cloud dari HP.
- `GET/POST /video/cloud/`, `POST /video/cloud/claim/`, `GET/DELETE /video/cloud/{take}/`. **402** tanpa langganan, **409** kalau penuh.
  Langganan berakhir: yang ada tetap bisa ditonton, diambil, dan dihapus.
- Biaya: 100 jam × 540 MB = 54 GB, sekitar US$0,54 per bulan di *Infrequent Access* dan US$1,0 di penyimpanan biasa (harga R2 mulai
  15 Maret 2027). Aturan pemindahannya: [deployment.md](deployment.md#photos-cloudflare-r2), langkah 5.

## Uji coba

- **2 Jan 2027, 1.3.0 (20), HP uji, colokan USB terpasang, baterai 100%:** 1 jam 42 menit sekali jalan (13:45 sampai 15:27), app tidak
  pernah mati atau menjeda. Baterai dari 43 ke 54 °C, `heat` tetap 0: satu derajat di bawah batas jeda. 21 potongan, 174,5 MB (sekitar
  103 MB per jam, halaman yang diam), semuanya sampai di R2 dalam 6 menit setelah selesai. 28 gambar per detik dari awal sampai
  akhir.
- **Sambungan antarpotongan, dari ujian yang sama.** Yang tersendat hanya di sini: sekitar 1 detik tidak terekam (sekali 3 detik),
  lalu gambarnya tersendat di detik 1 sampai 3,5 potongan baru, makin lama makin panjang (sampai 1,3 detik sekali diam). Suaranya
  utuh. Yang 1 detik: `camera_android_camerax` melepas `VideoCapture` di `stopVideoRecording` dan memasangnya lagi di
  `startVideoCapturing`, jadi kameranya ditutup dan dibuka lagi (terlihat di `dumpsys media.camera`). Dibetulkan di 1.3.0 (22), lihat
  "Kamera yang tetap terpasang".
- **Yang tersendat, dugaan pertama (1.3.0 (21)).** Di detik yang sama app mengambil gambar diam dari potongan sebelumnya untuk penonton:
  di HP uji lewat chip video yang juga sedang merekam (`media.stagefright.thumbnail.prefer_hw_codecs` = true), lalu digambar ulang dua
  kali lewat GPU dan dikodekan lagi (`preparePhoto`). Sekarang, selama merekam: dibuka dengan dekoder perangkat lunak (`LightStill.kt`,
  kalau gagal kembali ke cara lama), langsung sebesar 640, dan dikirim apa adanya (`asItIs`). Gambar terakhir, yang bisa menjadi sampul,
  tetap sebesar videonya. Lebih ringan, tetapi **bukan penyebabnya** (lihat di bawah).
- **2 Jan 2027, 1.3.0 (21), 20 menit (18:02 sampai 18:23):** 5 dari 5 potongan sampai di R2. Awal potongan sekarang mulus, tetapi
  sendatnya pindah: sekali per potongan mulai potongan kedua, di detik 63, 35 sampai 37, dan 31, paling lama 1,2 detik, lalu sekali
  kecil 8 sampai 11 detik sesudahnya. Di detik itu app tidak mengirim atau mengambil apa pun. Dugaan, belum terbukti: pembersihan
  sisa kamera dan perekam dari potongan sebelumnya. Sela antarpotongan 0,86 sampai 0,92 detik.
- **Kamera yang tetap terpasang (1.3.0 (22), `steady_camera.dart`, hanya Android).** `SteadyCamera` menggantikan `stopVideoRecording`
  milik paket: perekamnya tidak dilepas lagi dari kamera, kecuali setelah potongan yang gagal. CameraX sendiri memang siap merekam
  lagi begitu potongan sebelumnya selesai. Karena memakai bagian dalam paket, versinya dikunci (`camera_android_camerax: 0.7.6+5`):
  sebelum menaikkannya, baca dulu `stopVideoRecording` dan `startVideoCapturing` yang baru. Diukur di HP virtual, 2 Jan 2027:
  - Cara lama membuka sesi kamera baru di setiap sambungan, sela 590 sampai 631 ms. Cara baru satu sesi dari awal sampai akhir, sela
    364 sampai 409 ms. Foto di tengah dan rekaman sesudahnya tetap jalan; 40 potongan berturut-turut tanpa gagal, memori rata.
  - **Cara lama juga bisa menjatuhkan app** (2 dari 2 percobaan dengan potongan 0,7 detik; belum pernah terjadi di HP). Di 5 dari 7
    sambungan potongannya ditutup sebelum suaranya selesai: akhir suaranya hilang, dan sisanya masuk ke potongan berikutnya, yang lalu
    dimulai tanpa bentuk suara (`One-time muxer creation has already occurred`). Cara baru: 0 dari 41.
  - Sela cara baru naik sedikit demi sedikit kalau ada suara (0,4 ke 0,9 detik setelah 40 potongan), tanpa suara tidak. Cap waktu
    suaranya mundur 4 ms per potongan, tepat 32 bingkai di 8.000 Hz: HP virtual mendengar di 44.100 dan merekam di 8.000 Hz. Di HP yang
    merekam di 48.000 Hz itu paling banyak 0,7 ms per potongan. Belum diukur di HP.
  - **Masih harus dibuktikan di HP:** apakah sendat di tengah potongan ikut hilang. Caranya: rekam 11 sampai 16 menit sambil
    mengalirkan `logcat` HP ke komputer, lalu ukur gambarnya (`video_gaps.py`) dan keterlambatan suaranya (baris `AudioEncoder: data
    timestampUs`).
- **Pengiriman yang tersendat 3 menit:** satu `claim` menunggu R2 54 detik di server (biasanya 1 sampai 3), lalu satu pengiriman dari HP
  ke R2 menggantung 2 menit, saat internet di tempat itu kehilangan 40 sampai 50% paket. App mengulang sendiri, tidak ada yang hilang.
  Sejak itu server menunggu paling lama 20 detik lalu mengulang (`MEDIA_CLIENT_CONFIG`), masih di dalam 30 detik yang ditunggu app.
  Salinan di R2 memakan 0,3 sampai 4,2 detik (9, 30, dan 60 MB).
- Pencatat suhu (`video-trial.csv`) sudah tidak ada di app. Suhu sekarang: `dumpsys battery`; jam tiap potongan: `dumpsys media.camera`.
