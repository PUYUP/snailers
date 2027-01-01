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
A journal for your pages, on paper or on your phone, with washi and stickers.
```

**Full description** (maks 4000)

```
snailog is a journal for people who love making pages: junk journals, bullet journals, scrapbooks, cards and letters. Keep every page you make, everything you made it with, and watch other makers at work, live.

KEEP YOUR PAGES
• Add photos, a few words and hashtags to every creation
• Note which washi, stickers, paper and pens you used
• Dress a page in a washi pack: café, botanical, night sky and more
• Keep it private, share it by link, or show everyone

DECORATE WITHOUT PAPER
• Tape down washi, add stickers, write and draw on a page with your finger
• Turn your photos into stickers, postage stamps, washi and paper
• Watch a page being made again, and share it as a video
• Works without internet, and your journals follow you to a new phone
• Show the washi and stickers you made on your profile
• Free to use. With snailog PRO no washi runs out, and a journal becomes a PDF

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
• No camera on your face and no video to stream, just the page coming together
• Speak a note when your hands are full of glue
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
• New things are private until you choose to share them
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
| Phone screenshots | `phone-1-home.jpg` … `phone-8-book.jpg`, urut |
| 7-inch dan 10-inch tablet screenshots | `tablet-1-home.jpg` … `tablet-8-book.jpg`, urut; berkas yang sama di keduanya |
| App category | App, **Lifestyle** |
| Contact | `hello@snailog.com`, `https://snailog.com` |

**Release notes**: satu berkas per versi, semua bahasa sekaligus, tinggal ditempel. Yang berikutnya
[rilis-1.3.0.txt](rilis-1.3.0.txt). Teks, gambar, dan catatan soal jurnal digital baru dipasang bersama 1.3.0.

## App content

| Formulir | Jawaban |
|---|---|
| Privacy policy | `https://snailog.com/privacy/` |
| Ads | No, tidak ada iklan |
| App access | Sebagian terkunci: beri akun `demo@snailog.com` dan sandinya (jangan ditulis di repo ini) |
| Target audience | 13–15, 16–17, 18+. Tidak menarik bagi anak di bawah 13 |
| Advertising ID | No |
| Government / financial / health / news | No |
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
| Other user-generated content (cerita, catatan, tag, isi jurnal digital dan cara halamannya dibuat) | Optional | App functionality |
| App interactions (follow, like, stiker) | Optional | App functionality |
| Approximate location (mulai 1.3.0: hanya negaranya, dari zona waktu ponsel, untuk urutan feed) | Required | App functionality, Personalization |
| Crash logs, Diagnostics (Sentry) | Optional | Analytics |
| Device or other IDs (token notifikasi Firebase) | Optional | App functionality |

Tidak dicentang: lokasi persis, kontak, pesan, kalender, riwayat web, kesehatan, video. Suara
diubah menjadi teks oleh layanan suara ponsel; server kita tidak pernah menerimanya.

"Shared: No" berlaku karena Cloudflare, Resend, Firebase, RevenueCat dan Sentry bekerja untuk kita (service provider),
dan karya publik dibagikan oleh pengguna sendiri.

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
