# Modul hobi dan app per hobi

snailog terdiri dari beberapa **modul**, satu per hobi analog: Journaling, Stop motion,
Spot post (pesan yang hanya bisa dikirim dan dibaca di satu tempat), Bonsai, Fishing, dan
seterusnya. **Tiap hobi dirilis sebagai app sendiri** (*snailog journal*, *snailog catch*,
*snailog bonsai*, ...) di atas **satu backend**. Semua app memakai akun yang sama (sekali
daftar, masuk di app mana pun), dan satu sistem bersama (inventory, feed, live, aktivitas,
notifikasi) yang setiap datanya ditandai modulnya.

## Backend (`apps/modules`)

- **Registry di kode** (`registry.py`): `Module` (slug + nama) dan status `available` /
  `coming_soon`. Modul baru = rilis (kode di backend dan app), bukan pengaturan.
  `path` adalah bagiannya di web: `snailog.com/<path>/@handle`.
- **Identitas app**: tiap app mengirim header **`X-Snailog-App: <slug modul>`**
  (`apps/modules/clients.py`, diizinkan di CORS). Dipakai untuk kotak masuk dan perangkat push
  app itu (lihat Notifikasi). Tanpa header: klien umum (semua modul).
- **`Item.module`** (default `journaling`, migrasi `collection.0011`): inventory, karya, feed dan
  live session (lewat karyanya) milik satu modul. Item baru hanya bisa dibuat di modul yang
  `available`; bahan dan karya harus dari modul yang sama.
- **Filter `?module=`** (`apps/modules/filters.py`) di `collection/items/`, `items/count/`,
  `tags/`, `feed/`, `live/` dan `activity/`. Tanpa filter: semua modul. Nilai yang tidak
  dikenal: 400. `feed/collected/` dan halaman author tetap lintas modul.

| | |
|---|---|
| `GET /api/v1/home/` (`?module=`) | intipan untuk home: jumlah + 3 foto terbaru materials, tools, creations; foto feed (tanpa yang sensitif); berapa yang live |
| `GET /api/v1/stats/` (`?module=&start=&end=&utc_offset=`) | statistik satu rentang (lihat [stats.md](stats.md)); ringkasannya ada di `home/` |
| `GET /api/v1/modules/` | semua modul + `status` |

## Mobile: satu workspace, satu app per hobi (`mobile/`)

```
mobile/
  pubspec.yaml               workspace (pub workspaces): satu lockfile untuk semua
  packages/snailog_api/      client hasil generate (`make sync`)
  packages/snailog_core/     semua yang dipakai bersama: masuk, jaringan, tema, UI,
                             inventory, feed, live, profil, notifikasi + push, home grid
  apps/journal/              snailog journal (com.snailog.journal): main.dart, android/,
                             ios/, web/, env/, ikon; Firebase dan listing store sendiri
```

- **Satu app = satu `Hobby`** (`snailog_core`, `features/modules/hobbies.dart`): modul, nama app,
  nama hobi, ikon, warna, dan sebutan untuk bahan dan alatnya (`materialsLabel`,
  `toolsLabel`).
  `main.dart` app mengisi `hobbyProvider` lalu menjalankan `SnailogApp`. Itu saja isinya.
- `SnailogApp` membungkus semua halaman dengan `ModuleScope`, jadi daftar item, feed, live dan
  item baru otomatis milik hobi app itu. Dio mengirim `X-Snailog-App` di setiap request.
- **Home** (`/`, `features/home/app_home_page.dart`): halaman scrapbook berisi bagian app, bukan
  modul. Dua kartu setara di atas: **Paper journal** (tombol Log a creation; tile Materials, Tools, Live, Journal book)
  dan **Digital journal** (tombol New page, langsung ke halaman baru di buku yang sedang dipakai; tile
  Sticker, Postage, Ink stamp, Collection; hanya dengan `JOURNAL_CANVAS`),
  lalu **Planner** (`canvas/planner_paper.dart`, juga dengan `JOURNAL_CANVAS`): tugas hari ini dari semua planner,
  paling banyak empat dan bisa dicentang di sana, jadwal terdekat, dan yang belum selesai dari sebelumnya. Tanpa
  planner hanya kartu kecil untuk membuatnya; begitu ada planner pertama kartunya naik ke paling atas, sekali
  (`home_planner`), sesudah itu tetap di mana orangnya menaruhnya. Lalu Feed, My stats, dan sebaris Notifications + Account. Kartu ditahan lalu digeser untuk
  mengubah urutannya; urutan disimpan di HP itu (`home_order.dart`, kunci `home_order`), dan kartu
  baru di versi berikutnya masuk di tempat asalnya. Kabar (yang live, versi baru, langkah pertama)
  tetap di atas dan tidak ikut digeser. Akhir bulan dan tahun diingatkan siput di kepala halaman
  (lihat [stats.md](stats.md)).
  Yang belum punya apa-apa ditanya dulu "Where do you want to start?" (`start_paper.dart`): Paper
  memunculkan tiga cap langkah pertama, Digital membuka halaman pertama; kartu pilihannya naik. Tiap
  bagian selembar kertas yang ditempel washi tape (`ui/washi.dart`: `TapedPaper`, `WashiTape`),
  sedikit miring dan setinggi isinya, dengan intipan isi: jumlah dan foto terbaru, siapa yang live,
  belum dibaca. Intipan itu satu permintaan, `GET /api/v1/home/?module=` (`apps/home`,
  `home_providers.dart`), dibaca ulang setiap kembali ke home; bila gagal dibiarkan kosong. Tidak ada tab bar; tiap bagian terbuka penuh (`/feed`, `/materials`, `/tools`,
  `/live`, `/me`, `/notifications`, `/profile`) dan tombol ⊞ Home (`HomeButton`) kembali ke sini.
- **Versi baru dan rating** (`features/store_talk/`, hanya Android): Google Play sendiri yang ditanya,
  server tidak ikut. *Versi baru*: ditanya saat app dibuka dan saat kembali ke depan setelah 6 jam;
  bila ada, home menampilkan kertas "A new version is here". *Update* memasang lewat Play tanpa
  keluar dari app (gagal: halaman Play dibuka), *Later* menyembunyikan versi itu 7 hari. *Rating*:
  jendela Play diminta di home tepat setelah menerbitkan creation, mulai creation ketiga, paling
  sering tiap 120 hari. Play yang memutuskan apakah jendelanya muncul, dan melarang pertanyaan
  pendahuluan ("suka app ini?") maupun tombol untuk membukanya. Keduanya diam di build yang tidak
  dipasang dari Play, jadi mencobanya hanya bisa lewat Internal testing.
- **Pembuka** (`features/welcome/`, `/welcome`): sekali per perangkat, untuk yang belum masuk. Siput
  melintas dan nama app muncul (3,4 detik, ketuk untuk melewati), tiga adegan cerita yang digambar,
  pilih bahasa, lalu *Create an account* / *Sign in*. `welcomedProvider` (kunci `welcomed`)
  mengingatnya; yang sudah masuk dari versi lama tidak melihatnya. Saat animasi dimatikan di ponsel,
  adegannya langsung selesai. Adegan digambar pada 320 × 300 (`scenes.dart`) dan menyesuaikan layar.
- Fitur khusus satu hobi (peta untuk catch, kamera untuk stop motion) tinggal di app-nya, supaya
  app lain tidak membawa dependensi native yang tidak dipakai.
- Perintah: `make run APP=journal`, `make run-web APP=journal`; `make test-mobile` menguji client,
  core dan semua app.

## Menambah app hobi baru

1. Backend: status `available` untuk modulnya di `registry.py`; model/API khusus hobinya di app
   Django sendiri bila perlu.
2. `cp -r mobile/apps/journal mobile/apps/<hobi>` lalu ganti: nama paket di `pubspec.yaml`, isi
   `Hobby` di `lib/main.dart`, bundle ID (`com.snailog.<hobi>`) di
   `android/app/build.gradle.kts` + folder Kotlin `MainActivity` + `ios/Runner.xcodeproj`, nama
   tampilan (`AndroidManifest.xml`, `Info.plist`, `web/`), ikon, dan `env/`.
3. Tambahkan `apps/<hobi>` ke `workspace:` di `mobile/pubspec.yaml`, lalu `flutter pub get`.
4. Firebase: tambahkan app Android/iOS-nya di project Firebase yang sama dan isi `FIREBASE_*` di
   `env/` app itu.

## Aliran aktivitas (`apps/activity`)

Satu aliran untuk semua hobi, seperti activity di BuddyPress. Feed tiap modul adalah aliran
ini yang difilter ke modulnya.

- **`Activity`**: `actor`, `module`, `type`, `item` (selalu ada: karya, pohon, tangkapan…),
  `live_session` (opsional), `payload`, `occurred_at`.
- **Jenis sekarang**: `published` (karya terbit), `went_live` (mulai live), `finished_live`
  (live selesai **dan** karyanya terbit: satu aktivitas, bukan dua). Live yang dibatalkan
  tidak terlihat lagi oleh orang lain; `went_live`-nya hanya tampil selama live berjalan atau sesudah karyanya terbit.
- **Ditulis oleh service modul** lewat `activity.record(...)`, dalam transaksi perubahannya:
  `collection.create_item` / `collection.publish` (`announce=False` bila pemanggil mencatat
  aktivitasnya sendiri) dan `live.start` / `live.finish`. Modul baru menambah jenisnya di
  `Activity.Type` lalu memanggil `record`.
- **Siapa yang melihat tidak disalin**: dibaca dari item saat aliran dibaca (`queries.stream`):
  public, tidak diarsipkan/di-takedown, bukan dari/ke orang yang diblokir, bukan item yang
  disembunyikan; karya harus sudah terbit, kecuali `went_live`. Item jadi private = semua
  aktivitasnya hilang dari feed.
- `GET /api/v1/activity/?module=&author=`: terbaru dulu, cursor. Tiap entri membawa `creation`
  (kartu feed lengkap; `published_at` null selama masih dibuat live) dan data live datar
  (`live_session_id`, `is_live`, `live_status`, `live_seconds`, `live_cover`).
- Migrasi `activity.0002` mengisi aliran dari data lama.
- App: tab Feed › Latest = `ActivityList` (`feed/presentation/activity_list.dart`): `published`
  memakai `FeedCard`, `finished_live` sama dengan label "Made live" + durasinya, `went_live` memakai
  `LiveActivityCard`; jenis yang belum dikenal app dilewati. Collected dan pencarian #hashtag
  tetap daftar karya (`/feed/`).

## Follow (`apps/feed`)

- `Follow(follower, followed)`; `POST/DELETE /feed/authors/{handle}/follow/` (mengembalikan profil).
  Profil author memuat `follower_count`, `following_count`, `is_following`.
- Tidak bisa follow diri sendiri atau orang yang memblokir/diblokir; **blokir memutus follow dua arah**.
- Like, collect, follow dan blokir ditulis lewat `apps/feed/services.py` (beserta notifikasinya).

## Notifikasi (`apps/notifications`)

Satu kotak masuk per orang: **home** menampilkan semuanya, **tiap modul** hanya miliknya
(`module`; kosong untuk yang bukan soal satu hobi, mis. pengikut baru).

| Jenis | Kapan | Modul |
|---|---|---|
| `liked`, `collected` | orang lain me-like / collect karyaku | modul karya |
| `stickered` | orang lain menempel stiker di karyaku | modul karya |
| `followed` | seseorang mulai mengikutiku | — |
| `taken_down` | moderator menurunkan itemku (alasan tampil, moderatornya tidak) | modul item |
| `following_published` | orang yang kuikuti menerbitkan karya publik (juga lewat live) | modul karya |
| `following_went_live` | orang yang kuikuti mulai live publik | modul karya |
| `following_planned_live` | orang yang kuikuti merencanakan live | modul rencana |
| `reminded_live`, `planned_live_off` | live yang kuminta diingatkan mulai / dibatalkan | modul rencana |
| `planned_live_soon` | 15 menit sebelum rencanaku sendiri | modul rencana |
| `discovered_live` | live dari orang baru, selama mengikuti <3 orang | modul karya |
| `month_book` | pengingat: buku bulan lalu siap dibuat | modul karya |
| `this_week` | pengingat: tantangan minggu ini | jurnal |

- Ditulis service dalam transaksi perubahannya (`notifications.notify` / `notify_followers`,
  dipanggil dari `feed.services`, `activity.record`, `collection.take_down`). Tidak ada notifikasi
  untuk aksi ke milik sendiri. Unlike/uncollect/unfollow menarik kembali notifikasi yang **belum dibaca**.
- Notifikasi tentang milik orang lain yang kini privat, diturunkan, atau dari live yang dibatalkan tidak tampil dan
  tidak dihitung (`services._told`, dibaca saat kotak masuk dibuka); terbit lagi = tampil lagi.
- Teksnya dibuat server (`texts.py`), sama untuk kotak masuk dan push.

| | |
|---|---|
| `GET /notifications/?module=&unread=` | kotak masuk, terbaru dulu (cursor) |
| `GET /notifications/unread-count/` | `{count, modules: [{module, count}]}` |
| `POST /notifications/read/` | `{ids?}` / `{module?}` / `{}` (semua) |
| `POST /notifications/devices/` · `devices/unregister/` | daftarkan / lepas token FCM perangkat ini |
| `GET`, `PUT /notifications/writing/` | pengingat menulis di jam pilihan sendiri (per app) |

### Setelan dan jam tenang

- `GET/PATCH notifications/settings/`: `live`, `discover`, `published`, `comments`, `reactions`, `followers`,
  `reminders` (bawaan nyala). Mati = HP tidak berbunyi, kotak masuk tetap terisi; `discover` mati = tidak ada sama
  sekali.
- **Di Android ada tiga saluran** (`push.py`, dibuat app di `push_service.dart`), masing-masing punya sakelar sendiri di
  pengaturan HP: `moments` ("Pengingat dan live") dan `comments` muncul di atas layar; `news` berbunyi tanpa menghalangi.
- `discovered_live` ditawarkan setelah foto ke-3 sebuah live public yang tidak sensitif dari pembuat
  yang pernah menerbitkan; hanya jam 9–21 waktu HP penerima (`Device.utc_offset`), jeda ≥20 jam.
- Push live membawa foto dan kedaluwarsa setelah 1 jam; tidak dikirim lagi bila live sudah selesai.

### Pengingat dari snailog

`apps/notifications/reminders.py`, tiap jam lewat Celery beat, untuk yang di tempatnya sedang jam 18.
Paling banyak satu per minggu, bisa dimatikan ("Reminders"), dan hanya ke HP yang app-nya mengenalnya
(`Device.reminds`), jadi versi lama tidak mendapat notifikasi yang tidak bisa dibukanya.

- **Buku bulan lalu**, tanggal 1–7: untuk yang membuat 3 karya atau lebih bulan lalu. Dibuka di
  `/stats/book?month=2026-11`.
- **Tantangan minggu ini**, Jumat: untuk yang sudah 2 hari tidak membuka app, 3 hari tidak mendapat kabar
  apa pun, dan belum ikut. Dibuka di halaman hashtag-nya.
- Yang tidak membuka app selama 30 hari tidak dipanggil kembali.

### Waktunya menulis (jam pilihan sendiri)

`apps/notifications/writing.py`, `GET/PUT notifications/writing/` (`enabled`, `time`, `days` 1 = Senin; `zone` dan
`utc_offset` dari HP). Satu per orang per app (`WritingReminder`). Hanya bunyi di HP, tidak masuk kotak masuk.

- Tiap menit Celery beat mengambil yang `next_at`-nya sudah lewat (indeks parsial), langsung menghitung jam berikutnya, lalu
  mengirim per 100. Terlambat lebih dari 30 menit (server sempat mati): dilewati.
- **Selalu berbunyi pada jam yang dipilih.** Melewatkan hari yang sudah ditulisi adalah pilihan tersendiri (`unless_written`,
  bawaan mati): ada karya baru/terbit, atau halaman jurnal digital yang diubah, sejak jam 4 pagi. Yang mengingatkan jam 00:30
  masih dihitung hari sebelumnya. `next_at` di jawaban API selalu jam yang benar-benar akan berbunyi.
- Jamnya ikut tempat: HP mengirim nama zona waktunya (`Asia/Jakarta`, kanal native `snailog/phone`) saat memilih jam dan tiap
  kali mendaftarkan perangkat; pergantian jam musim panas dihitung server. Zona yang tidak dikenal: pakai selisih menitnya.
- Kalimatnya berganti tiap hari dan mengikuti waktu (pagi, siang, malam). Yang baru menggantikan yang lama di layar (`tag`), dan
  HP yang mati lebih dari 2 jam tidak menerimanya lagi.
- Di app: kertas pertama di Pengaturan notifikasi, dan ikon alarm di halaman Jurnal digital. Bila notifikasi snailog dimatikan
  di HP, halaman itu mengatakannya dan membuka pengaturan HP.

### Push (FCM)

- Setelah commit, task Celery `send_push` mengirim ke semua perangkat penerima lewat **FCM HTTP v1**
  (`push.py`, tanpa dependensi tambahan: JWT akun layanan → token OAuth, di-cache). Token yang
  ditolak FCM (`UNREGISTERED`/404) dihapus. Tanpa kredensial: push mati, kotak masuk tetap jalan.
- App (`features/notifications/application/push_service.dart`): setelah masuk, minta izin, kirim
  token, dengarkan pesan (foreground: muat ulang lonceng) dan ketukan (buka halaman terkait,
  tandai dibaca). Token didaftarkan lagi saat app dibuka kembali bila yang terakhir gagal atau sudah lebih
  dari 6 jam. Saat keluar: lepas token **sebelum** sesi dicabut. Mati di web dan bila nilai
  `FIREBASE_*` kosong.
- App memakai token registrasi FCM (`getToken`/`onTokenRefresh`), bukan API `register()` yang baru
  (berbasis Firebase Installation ID, mati secara default di Android/iOS). Ganti di kedua sisi
  sekaligus bila mau pindah.

**Menyalakan push:**
1. Firebase console: satu project, lalu tambahkan app Android dan iOS untuk tiap app hobi
   (`com.snailog.journal`, `com.snailog.catch`, ...). Project-nya `snailog-app`; app journal sudah
   terdaftar (`firebase apps:sdkconfig ANDROID --project snailog-app` menampilkan nilainya).
2. Backend: Project settings › Service accounts › *Generate new private key*; isi
   `FCM_SERVICE_ACCOUNT_JSON` dengan isi file JSON itu (satu nilai env).
3. Tiap app: isi `mobile/apps/<hobi>/env/<env>.json`: `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`,
   `FIREBASE_ANDROID_API_KEY`, `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_API_KEY`,
   `FIREBASE_IOS_APP_ID` (dari pengaturan tiap app di Firebase). Tidak perlu
   `google-services.json` / `GoogleService-Info.plist`.
4. iOS: unggah APNs auth key ke Firebase (Cloud Messaging), lalu di Xcode aktifkan capability
   *Push Notifications* dan *Background Modes › Remote notifications*.

**Per app:** dengan header `X-Snailog-App`, kotak masuk dan jumlah belum dibaca suatu app berisi
notifikasi hobinya **ditambah yang umum** (pengikut baru); "tandai semua dibaca" juga hanya untuk
kotak masuk itu. `Device.app` mencatat app pemilik token; push notifikasi suatu hobi hanya ke app
hobi itu, yang umum ke semua app orang itu.

App: kotak Notifications di home (dengan badge) dan lonceng di header tiap bagian membuka
`/notifications` (kotak masuk app ini).

## Ide, belum disepakati

- Ikon tile digambar sendiri (sekarang ikon Material).
