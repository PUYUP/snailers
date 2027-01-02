# Google Play: isi formulir

Teks toko dalam bahasa Inggris (en-US), tinggal disalin; 12 bahasa lain di folder [listing](listing/). Gambar dibuat oleh [make.py](make.py).
Setiap fitur baru: perbarui teks di sini, lalu di Play Console.

## Main store listing

**App name** (maks 30)

```
snailog: Journal & Stationery
```

**Short description** (maks 80)

```
Paper journal, digital journal and planner, with washi, stickers and pens.
```

**Full description** (maks 4000)

```
snailog is a journal for people who love making pages: junk journals, bullet journals, scrapbooks, cards and letters. Make them on paper, with a finger on your phone, or in a planner of your own. Keep every page you make, everything you made it with, and watch other makers at work, live. Everything starts private, and you choose what others see.

KEEP YOUR PAGES
• Add photos, a few words and hashtags to every creation
• Note which washi, stickers, paper and pens you used
• Dress a page in a washi pack: café, botanical, night sky and more
• Keep it private, share it with people you choose or your followers, or show everyone

DECORATE WITHOUT PAPER
• Tape down washi, add stickers, write and draw on a page with your finger
• Turn your photos into stickers, postage stamps, washi and paper
• Watch a page being made again, and share it as a video
• Ask a page to take you back: your phone rings on that day, and you write yourself an answer
• Works without internet, and your journals follow you to a new phone
• Show the washi and stickers you made on your profile
• Free to use. With snailog PRO no washi runs out, and a journal becomes a PDF

PLAN YOUR DAYS
• A page for each day, week, month or year: schedule, tasks, habits, mood and notes
• Type, or write on the lines by hand with a stylus or your finger: it stays your own handwriting
• Gather planners: work and hobby side by side in one week, weeks in a month, months in a year
• Reminders ring on your phone, also without internet
• Move, turn, recolor and resize every part, then add washi and stickers
• As many planners as you like, each with a look of its own
• All of it free

KNOW WHAT YOU HAVE LEFT
• Materials and tools with photos, amounts, prices and shops
• See what is running low, and about how long it will last
• A wishlist for the next haul
• The history of every sheet, roll and pen: which pages it ended up on

SHOW OFF YOUR PENS
• Pick what others see in your drawer, with four favorites on top
• Look through other makers' drawers and see the pages each thing ended up on
• "I want one too" puts it on your wishlist
• One link to your page for your bio, off until you turn it on

MAKE IT LIVE
• Go live while you work: photos and notes land on a timeline as you go
• Live just for yourself, for people you choose, your followers or everyone: it always starts private
• No camera on your face and no video to stream, just the page coming together
• Speak a note when your hands are full of glue
• Record the sound of your pen and paper, or film all of it, and play it back later
• Plan a live, and people can ask for a reminder
• Turn a finished live into a short video

FIND YOUR PEOPLE
• A feed of fresh pages from other makers
• Follow makers and hear when they go live
• React with stickers, collect the pages you love
• Follow hashtags, and join the challenge of the week

LOOK BACK
• Stats: time spent, materials used, your busiest months
• Your year in review, ready to share
• Turn a month or a whole year into a journal book you can print

YOURS
• No ads, and we never sell your data
• Private by default: every journal, planner and live, until you share it
• Location details are removed from your photos
• Delete your account and everything in it, right in the app
• In 13 languages

Made for slow evenings, by people who also own too much washi tape.

Questions or ideas? hello@snailog.com
```

### Bahasa lain

Di **Main store listing**: *Manage translations* → *Manage your own translations* → tambah bahasanya, lalu salin tiga teksnya. Gambar yang
tidak diisi memakai gambar bahasa Inggris. Ditulis mesin, belum dibaca penutur aslinya. Mengubah teks
Inggris di atas berarti mengubah semuanya.

| Bahasa | Di Play | Berkas |
|---|---|---|
| Indonesia | id | [id.md](listing/id.md) |
| Melayu | ms atau ms-MY | [ms.md](listing/ms.md) |
| 日本語 | ja-JP | [ja-JP.md](listing/ja-JP.md) |
| 한국어 | ko-KR | [ko-KR.md](listing/ko-KR.md) |
| 繁體中文 | zh-TW dan zh-HK (teks yang sama) | [zh-Hant.md](listing/zh-Hant.md) |
| ไทย | th | [th.md](listing/th.md) |
| Deutsch | de-DE | [de-DE.md](listing/de-DE.md) |
| Français | fr-FR (boleh juga fr-CA) | [fr-FR.md](listing/fr-FR.md) |
| Español | es-419 dan es-ES (teks yang sama) | [es.md](listing/es.md) |
| Português (Brasil) | pt-BR | [pt-BR.md](listing/pt-BR.md) |
| Italiano | it-IT | [it-IT.md](listing/it-IT.md) |
| Polski | pl-PL | [pl-PL.md](listing/pl-PL.md) |

### Gambar dan isian lain

| Isian | Berkas / jawaban |
|---|---|
| App icon | [icon-512.png](icon-512.png) |
| Feature graphic | [feature-graphic.png](feature-graphic.png) |
| Phone screenshots | `phone-1-home.jpg` … `phone-8-year.jpg`, urut |
| 7-inch dan 10-inch tablet screenshots | `tablet-1-home.jpg` … `tablet-8-stats.jpg`, urut; berkas yang sama di keduanya |
| App category | App, **Lifestyle** |
| Contact | `hello@snailog.com`, `https://snailog.com` |

**Release notes**: satu berkas per versi, semua bahasa sekaligus, tinggal ditempel. Yang berikutnya
[rilis-1.3.0.txt](rilis-1.3.0.txt). Teks, gambar, dan catatan soal jurnal digital, planner, dan rekaman baru dipasang bersama 1.3.0.

## App content

| Formulir | Jawaban |
|---|---|
| Privacy policy | `https://snailog.com/privacy/` |
| Ads | No, tidak ada iklan |
| App access | Sebagian terkunci: beri akun `demo@snailog.com` dan sandinya (jangan ditulis di repo ini) |
| Target audience | 13–15, 16–17, 18+. Tidak menarik bagi anak di bawah 13 |
| Advertising ID | No |
| Government / financial / news | No |
| Health apps (wajib untuk semua app) | *My app doesn't provide any health features* ([alasannya](#health-apps)) |
| Foreground service permissions (mulai 1.3.0) | Microphone ([jawabannya](#foreground-service-mikrofon)) |
| Child safety standards | `https://snailog.com/child-safety/`, kontak `hello@snailog.com` |

Petunjuk App access:

```
Choose "Sign in" and use the email and password above. No code or second step is needed.
```

### Content rating (IARC)

Kategori: pilih yang untuk aplikasi sosial / komunikasi, karena ada feed publik.

- Kekerasan, seks, bahasa kasar, narkoba, judi: **No**. Pornografi dilarang di aturan komunitas.
- Pengguna berinteraksi atau bertukar konten: **Yes**. Konten bisa dilihat publik: **Yes**.
- Bisa memblokir pengguna dan melaporkan konten: **Yes**; laporan diperiksa moderator: **Yes**.
- Membagikan lokasi pengguna: **No**.
- Pembelian digital: **Yes** (langganan snailog PRO).

### Data safety

Mengumpulkan data: **Yes**. Dienkripsi saat dikirim: **Yes**. Akun dibuat dengan email + sandi atau
OAuth (Google). Hapus akun: `https://snailog.com/delete-account/`.

Semua baris di bawah: **collected**, bukan shared, tidak ephemeral.

| Jenis | Wajib? | Tujuan |
|---|---|---|
| Name | Optional | App functionality, Account management |
| Email address | Required | App functionality, Account management |
| User IDs (@handle) | Required | App functionality, Account management |
| Purchase history (harga dan toko yang dicatat sendiri) | Optional | App functionality |
| Photos | Optional | App functionality |
| Voice or sound recordings (mulai 1.3.0: cuplikan yang dibagikan, dan rekaman utuh di cloud dengan PRO + Rekaman) | Optional | App functionality |
| Videos (mulai 1.3.0: video sesi live, disimpan di cloud dengan PRO + Rekaman) | Optional | App functionality |
| Calendar events (mulai 1.3.0: jadwal di planner, diketik sendiri; kalender ponsel tidak dibaca) | Optional | App functionality |
| Other user-generated content (cerita, catatan, tag, isi jurnal digital dan cara halamannya dibuat; mulai 1.3.0 juga tugas, kebiasaan, suasana hati, dan tulisan tangan di planner; siapa yang dipilih boleh melihat, dan grupnya) | Optional | App functionality |
| App interactions (follow, like, stiker) | Optional | App functionality |
| Approximate location (mulai 1.3.0: hanya negaranya, dari zona waktu ponsel, untuk urutan feed) | Required | App functionality, Personalization |
| Crash logs, Diagnostics (Sentry; mulai 1.3.0 juga angka kinerja ML Kit) | Optional | Analytics |
| Device or other IDs (token notifikasi Firebase; mulai 1.3.0 juga nomor acak ML Kit per pemasangan) | Optional | App functionality, Analytics |

Tidak dicentang: lokasi persis, kontak, pesan, riwayat web, kesehatan. Catatan yang diucapkan diubah
menjadi teks oleh layanan suara ponsel; server kita tidak pernah menerima suaranya. Sampai 1.2.1 suara,
video, dan kalender juga tidak dicentang: ubah bersama 1.3.0, tidak sebelumnya.

Tulisan tangan dibaca menjadi teks di ponsel sendiri oleh ML Kit dari Google
(`com.google.mlkit:digital-ink-recognition`); goresannya tidak dikirim ke Google. Yang dikirim ML Kit hanya jenis ponsel,
versi app, bahasa yang dipilih, kinerja, dan nomor acak per pemasangan, untuk diagnostik dan analitik, tidak diteruskan
ke pihak lain ([daftarnya](https://developers.google.com/ml-kit/android-data-disclosure)). Halaman privasi menyebutnya juga.

"Shared: No" berlaku karena Cloudflare, Resend, Firebase, RevenueCat dan Sentry bekerja untuk kita (service provider),
dan karya publik dibagikan oleh pengguna sendiri.

### Health apps

Planner mencatat kebiasaan dan suasana hati, tetapi tidak memberi saran, ukuran, atau klaim kesehatan. Google menyebut contoh
"fitness trackers, nutrition trackers, sleep trackers, and stress management apps"
([aturannya](https://support.google.com/googleplay/android-developer/answer/13996367)); pencatat suasana hati tidak
disebut. Karena itu: tanpa fitur kesehatan. Jangan menulis "kesehatan mental" atau sejenisnya di teks toko.

### Foreground service: mikrofon

Diminta begitu bundle dengan `FOREGROUND_SERVICE_MICROPHONE` diunggah
([aturannya](https://support.google.com/googleplay/android-developer/answer/13392821)). Pilih **Background Audio Access**.

```
The user records the sound of their journaling: pen, paper, scissors. Recording starts only when the user taps the record button, and continues while the screen is off or another app is open, because their hands are busy with the page for an hour or more. A notification is shown the whole time, and the user can pause or stop at any moment. Nothing is recorded without that tap.
```

Kalau tugasnya ditunda atau dihentikan sistem:

```
The recording would have a gap or end early. The sound of that moment is lost for good, because it can't be recorded again.
```

Video contohnya (tautan YouTube, boleh *unlisted*, 30 sampai 60 detik, rekaman layar):

1. Buka jurnal digital, halaman mana saja.
2. Ketuk **Record sound**, izinkan mikrofon; cangkangnya berubah menjadi tombol berhenti.
3. Turunkan panel notifikasi: pemberitahuan rekamannya terlihat.
4. Ke layar utama ponsel, buka app lain sebentar, panel notifikasi lagi: masih merekam.
5. Kembali ke snailog, ketuk cangkangnya, **Stop**, lalu putar hasilnya.

Pakai app berbahasa Inggris dan akun demo, tanpa nama atau email sendiri di layar.

### Alarm tepat waktu

`SCHEDULE_EXACT_ALARM` untuk pengingat planner; pengguna mengizinkannya sendiri lewat pengaturan ponsel. Kalau ditanya:

```
The planner rings at the minute the user chose for an appointment or a task. Without this permission it still works, but can ring late.
```

## Urutan di Play Console

1. Simpan salinan `mobile/apps/journal/android/upload.jks` dan `key.properties` di luar komputer ini.
2. **Create app**: nama di atas, English (US), App, Free.
3. **Test and release → Internal testing**: unggah `app-release.aab` (`make release-android`), tambah
   email sendiri sebagai penguji.
4. **App integrity → App signing**: salin SHA-1 *App signing key* ke Firebase → Project settings →
   `com.snailog.journal` → Add fingerprint. Tambahkan juga SHA-1 *Upload key*. Tanpa ini login Google
   gagal di aplikasi dari Play.
5. Pasang dari tautan penguji (hapus dulu aplikasi lama). Coba: login Google, foto, live, notifikasi.
6. Isi **App content** dan **Main store listing** dari halaman ini.
7. Ikuti juga yang diminta dasbor untuk akun: verifikasi pengembang dan status trader.
8. **Production** → pilih negara → *Promote* rilis dari Internal testing (bundle yang sama). Rilis pertama
   langsung ke semua pengguna di negara itu; rilis bertahap baru bisa untuk pembaruan. Nyalakan
   *Managed publishing* supaya terbitnya menunggu kita, bukan begitu lolos review.
9. Sesudah tampil: isi `PLAY_URL` di `site/build.py`, lalu `make site-deploy`.

### Untuk 1.3.0

1. Internal testing dengan bundle 23 (15 berhenti begitu dibuka, 16 sampai 22 belum selesai; jangan dipakai), catatan dari `rilis-1.3.0.txt`. App yang dipasang dari komputer harus dihapus dulu: tanda
   tangannya lain. Rekaman yang hanya ada di HP ikut hilang, jadi simpan di cloud dulu.
2. App content: Data safety (baris "mulai 1.3.0"), Health apps, Foreground service. Lalu teks dan gambar toko, semua bahasa.
3. **Sebelum dikirim untuk review**: `PRIVACY_OUT = True` dan `UPDATED` di `backend/apps/core/legal.py`, `make site-deploy`, deploy
   backend. Google membaca halaman privasi saat menilai, dan isinya harus sama dengan Data safety.
4. Promote ke Production, kirim, tunggu lolos, lalu **Publish changes**.
5. Saat itu juga `DIGITAL_OUT = True`, `make site-deploy`, deploy backend: halaman depan, bantuan, dan panduan ikut.
