# Feed, Live, profil

Tiap hobi adalah app sendiri (lihat [modules.md](modules.md)). Home-nya adalah grid berisi
bagian app: **Feed · Materials · Tools · Live · Creations · Notifications · Account** (`/feed`,
`/materials`, `/tools`, `/live`, `/me`, ...), masing-masing terbuka penuh dengan tombol Home kembali ke grid.
Feed dan Live hanya menampilkan hobi app itu (`?module=`). Feed › Latest dibaca dari aliran aktivitas
bersama (`/api/v1/activity/`, lihat [modules.md](modules.md#aliran-aktivitas-appsactivity)). Foto memakai **rasio
aslinya**, dikirim API sebagai `aspect_ratio`; hanya avatar yang dipotong persegi
(`apps/core/uploads.py`).

| Tab | Segmen | Tombol + |
|---|---|---|
| Feed | Latest · Collected; cari `#hashtag` | — |
| Materials | Owned · Wishlist · Used up | material baru (di Wishlist: item `wanted`) |
| Tools | Owned · Wishlist · Retired | tool baru (di Wishlist: item `wanted`) |
| Live | Now · Recent | Start (atau "Your session" bila sedang live) |
| Creations | Finished · Drafts · Archive (profil ada di Account) | creation baru |

**User baru** melihat "Three stamps to start" di atas Home (`features/home/first_steps.dart`): bahan
pertama, creation pertama, live pertama, satu stempel tiap langkah. Muncul bila belum punya creation,
hilang setelah ketiganya atau "Skip"; ingatannya di perangkat, dihapus saat keluar. My stats baru
tampil setelah ada creation. Datanya dari `GET /api/v1/home/` (`been_live`).

## Profil publik (`apps/users`)

`Profile`: `@handle` (huruf kecil, 3–30 karakter a-z 0-9 _ ., unik), bio (160), avatar persegi.
Nama yang tidak bisa diambil ada di `apps/users/handles.py`: kata milik app (`admin`, `support`, `official`, …), semua
yang memuat *snailog* atau *snailstamp*, dan yang mirip (satu huruf beda, kurang, lebih, atau tertukar; angka sebagai
huruf; titik dan garis bawah diabaikan). Yang sudah punya tetap punya, dan akun staf boleh memakainya.
Yang tampil ke orang lain: nama, handle, avatar, bio. **Email tidak pernah tampil.**
`GET/PATCH /api/v1/users/me/profile/`, `POST/DELETE /api/v1/users/me/profile/avatar/`.

Halaman author di app: tab **Creations** dan **Drawer** (`features/drawer/`).

| | |
|---|---|
| `feed/authors/{handle}/` | profil + `drawer` (jumlah), `drawer_tags`, `favorites`, `web_url` |
| `feed/drawer/` | `?author=&tag=`: isi drawer |
| `feed/drawer/{id}/` | satu item: foto, `times_used`, `seen_on` |
| `feed/drawer/{id}/wish/` | POST/DELETE: taruh di wishlist-ku ("I want one too") |
| `feed/drawer/{id}/report/` | POST laporkan |

### Halaman di web: `snailog.com/journal/@handle`

Untuk ditaruh di bio Instagram dan semacamnya; terbuka tanpa app dan tanpa akun.

- **Mati sampai dinyalakan**, per hobi: `Profile.web_pages` (daftar modul). `users/me/profile/`
  punya `web_page` dan `web_url` untuk hobi app yang memanggil (`X-Snailog-App`).
- Bagian alamat per hobi: `ModuleInfo.path` di `apps/modules/registry.py` (`journal`, `bonsai`,
  `fishing`…). Nama yang sama bisa punya halaman di tiap hobi.
- Isinya (`apps/feed/web.py`, server: `/u/<hobi>/<handle>/`): nama, avatar, bio, 12 karya dan 12
  isi drawer terbaru yang `public` dan tidak sensitif. `noindex`; 404 bila mati.
- snailog.com meneruskan `/<hobi>/@<handle>` ke server lewat `site/worker.js`. Alamat dasarnya
  `SITE_URL`; kosong = alamat server sendiri.

## Feed (`apps/feed`)

- Isi: creation dengan visibility `public`, dan yang untuk pengikut atau orang pilihan bagi mereka
  (`rules.shown_to`, [people.md](people.md)), sudah terbit (`published_at`), tidak diarsipkan,
  tidak di-*take down*; urutannya [di bawah](#urutan-untukmu). Dikurangi yang disembunyikan/dilaporkan oleh si pembaca,
  dan dari orang yang ia blokir **atau yang memblokirnya**.
- Kartu: foto (70% lebar) di samping daftar bahan & alat (30%): bahan dulu, lalu alat; yang
  privat hanya dihitung ("+2 private"). `sensitive` → foto diburamkan sampai diketuk.
- Interaksi: **like**, **collect** (simpan; segmen Collected), **stiker** (enam kalimat tetap,
  `Sticker.Kind`; satu dari tiap jenis per orang per karya, tap lagi untuk mencabut), **komentar**
  ([di bawah](#komentar-appscomments)), **not interested** (hide),
  **report** (alasan + catatan; ikut menyembunyikan), **block** `@handle` (dua arah).
  Report juga ada di live yang sedang berjalan, barang di drawer, dan orang (`feed.report`;
  lapor lagi hal yang sama selagi belum diputus = mengubah laporan pertama).
- App: Account → *Blocked and reported* (`features/safety`): orang yang diblokir + Unblock, dan
  laporanku dengan hasilnya (In review / Removed / Within the rules). Nama yang tampil adalah
  nama saat dilaporkan (`Report.subject`), karena itemnya mungkin sudah tak boleh dilihat.
- Moderasi: laporan baru mengirim email ke `SUPPORT_EMAIL` (sekali per hal yang dilaporkan;
  keselamatan anak selalu, dengan "URGENT") berisi link ke admin Django → *Reports*. Antrean
  terbuka pada yang belum diputus, keselamatan anak dulu. Aksinya: *Take down…* (item hilang dari
  feed & halaman share, pemilik tetap punya dan diberi tahu; laporan tentang orang = akunnya
  ditangguhkan), *Take it down and suspend whose it is*, *Dismiss*. Satu keputusan menutup semua
  laporan tentang hal yang sama. Mengembalikan orang: centang *Active* di *Users*.
- Akun admin pertama: `docker exec -it snailstamp-backend-api-1 python manage.py createsuperuser`.
- API: `GET /api/v1/feed/` (`?author=`, `?tag=`), `feed/collected/`, `feed/{id}/`,
  `feed/{id}/like|collect/` dan `feed/{id}/stickers/{sticker}/` (POST/DELETE), `feed/{id}/hide|report/`,
  `feed/authors/{handle}/` (+ `block/`, `report/`), `feed/authors/blocked/`, `feed/reports/`,
  `live/{id}/report/`.

### Urutan "Untukmu"

Tab pertama (`GET activity/?sort=for_you`) menaruh yang dekat dulu. Setiap kiriman dianggap lebih baru dari
sebenarnya (`apps/feed/near.py`), lalu diurutkan dari yang terbaru:

| Kiriman dari | Dianggap lebih baru |
|---|---|
| Negara yang sama, orang yang diikuti, atau dengan hashtag yang diikuti | 3 hari |
| Bahasa yang sama, negara lain | 1 hari |
| Lainnya | 0 |

- Bila di dekatnya tidak ada yang baru, kiriman negara lain naik sendiri: feed tidak pernah kosong.
- Paling banyak dua berurutan dari satu orang, selama masih ada kiriman orang lain (`queries.apart`, seratus sekaligus).
- `Profile.country` dan `language` datang dari ponsel saat mendaftarkan perangkatnya (`apps/users/places.py`): nama zona
  waktu → negara. Tidak ada izin lokasi, tidak tampil ke siapa pun, ikut di *Download my data*. App sebelum 1.3.0
  tidak mengirim zona, jadi tidak ada yang dicatat.
- Tanpa `sort` (app lama, dan pilihan **Semua negara**): murni terbaru dulu. **Diikuti**, hashtag, profil dan tantangan juga.
- Live yang sedang jalan: semua negara tampil, yang dekat di depan (`live.queries.nearest_first`), juga di Home.
- Angkanya di server, jadi bisa diubah tanpa rilis app.

## Komentar (`apps/comments`)

Tampilan dan cara kerjanya mengikuti Threads. Tiap karya dan halaman jurnal digital yang dibagikan punya percakapan;
balasan bisa dibalas lagi sedalam apa pun (setelah 60 tingkat ditaruh di sebelahnya).

- **Isi**: ≤500 karakter, ≤4 foto (naik langsung ke R2), `@orang` (≤10 yang diberi tahu), `#hashtag`, link. Boleh foto saja.
- **Milikku**: diubah selama 15 menit, dihapus kapan saja. Bila sudah ada balasannya, tempatnya tetap ada, kosong.
- **Siapa yang bisa berkomentar**: siapa saja, pengikutku, yang kuikuti, atau tidak seorang pun. Bawaannya di Akun
  (`Profile.who_comments`), berlaku juga untuk yang sudah dibagikan; tiap karya bisa punya pilihan sendiri (`Item.who_comments`).
- **Pembuat** karya bisa menyematkan satu komentar dan menyembunyikan komentar orang lain: hanya ia dan penulisnya yang masih
  melihatnya, dan penulisnya tidak diberi tahu. Yang disembunyikan dikumpulkan di "N disembunyikan".
- **Laporan dan blokir** sama dengan yang lain; moderator bisa menurunkan sebuah komentar di admin. Dua orang yang salah
  satunya memblokir tidak melihat komentar satu sama lain.
- **Urutan**: Teratas (`rank`: suka + 2 × balasan, + 3 bila dari pembuatnya; bila sama, yang baru dulu) atau Terbaru.
  Balasan selalu dari yang pertama.
- Angka di balon menghitung komentar langsung, tanpa balasannya, dan hanya yang boleh dilihat pembacanya.
- Notifikasi: `commented`, `replied`, `mentioned` (setelan `comments`) dan `comment_liked` (setelan `reactions`). Ketukannya
  membuka komentar itu sendiri. Satu orang mendapat satu kabar per komentar.

| | |
|---|---|
| `feed/{item}/comments/` | GET (`?parent=`, `?sort=recent`, `?hidden=true` untuk pembuat; 2 balasan pertama ikut di `replies`), POST |
| `feed/{item}/comments/people/` | GET `?q=`: siapa yang bisa disebut, yang ikut bercakap dulu |
| `feed/{item}/comments/who/` | PUT: siapa yang bisa berkomentar di karya ini |
| `feed/comments/{id}/` | GET (dengan semua yang di atasnya), PATCH, DELETE |
| `feed/comments/{id}/like\|hide\|pin/` | POST/DELETE |
| `feed/comments/{id}/report/` | POST |

Di app (`features/comments/`): satu `conversationProvider` per karya untuk semua halamannya, jadi suka dan komentar baru
langsung sama di mana-mana. Yang dikirim langsung tampak ("Mengirim…") dan tetap jalan bila halamannya ditinggal; yang gagal
mengatakan sebabnya di tempatnya, dengan "Coba lagi". `id` dibuat di HP, jadi mencoba lagi tidak pernah menjadi dua. Yang
sedang ditulis tetap ada saat kembali, juga setelah HP menutup app. Daftar 20 per halaman; hanya yang terlihat yang digambar.

Yang tidak dibuat dari Threads: repost dan kutipan, GIF, suara, polling, "lihat aktivitas", dan persetujuan balasan.

## Live (`apps/live`)

Tanpa video: status + progres.

- **Start** (`POST /api/v1/live/`): membuat creation **draft** (belum terbit, tidak di feed)
  + sesi. Satu sesi aktif per orang.
- Selama live: status singkat (`PATCH`), timeline foto/catatan opsional
  (`POST live/{id}/updates/`), dan bahan yang dipakai di creation itu (alur biasa) muncul
  di timeline; bahan privat tampil tanpa nama bagi orang lain.
- **Video singkat** (pembuat, setelah selesai, bila ada foto): `POST /live/{id}/video/` meminta,
  `GET` menanyakan (`none | making | ready | failed`, `url`). Worker (antrean `videos`) menggambar
  ±15 detik 1080×1920 tanpa suara: foto jatuh satu per satu ke tumpukan, siput di garis waktu, ditutup
  hasil jadinya (`live/film.py` menggambar, `live/videos.py` mengatur). Paling banyak 8 foto, tersebar
  merata. Dibuat ulang hanya bila isinya berubah. Di app: tombol **Make a video** di panggung →
  `live_video_page.dart` (putar, lalu Share). Di dev perlu `make worker`. Batas per bulan: [pro.md](pro.md).
- **Sampul lain dari video** (pembuat, setelah terbit): `POST /live/{id}/cover/` dengan `moment` (id momen video) dan `photo`; lihat
  [video.md](video.md).
- **Siapa yang melihat**: live mulai **privat** (`StartSerializer.visibility`; app sebelum 1.3.0 mengirim pilihannya
  sendiri, dan di situ awalnya publik). Yang sudah direncanakan, jadi sudah diumumkan, mulai publik (`live_tab.dart`).
  Live privat tidak memberi tahu siapa pun; panggung dan kartunya memakai gembok di tempat jumlah penonton.
  Juga bisa untuk **orang pilihan** (yang lain boleh minta izin masuk) atau **pengikut**: [people.md](people.md).
- **Setelan selama live** (`PATCH live/{id}/`, hanya yang dikirim yang berubah): `status`, `name`,
  `visibility`, `sensitive`, `pack`. Di app: tombol slider di bawah mode panggung pembuat
  (`live_settings.dart`). Sesi sensitif tampil buram di daftar Live, kecuali bagi pembuatnya.
- **Rencana live** (`apps/live/plans.py`; `live/planned/`, `live/planned/{id}/remind/`): paling banyak
  5 sekaligus, ≤60 hari ke depan. Pengikut diberi tahu, siapa pun bisa minta diingatkan, pembuatnya
  diingatkan 15 menit sebelumnya (beat `tell_makers`, tiap 5 menit). Mulai live public dalam ±1 jam dari
  waktunya otomatis menjadi rencana itu; 1 jam lewat tanpa live = hilang dari daftar.
- **Finish** (`POST live/{id}/finish/`): siapa yang melihat hasilnya dipilih sekali lagi (`end_live_sheet.dart`) dan
  dikirim sebagai `visibility` bila lain dari selama live; "sedang live" tidak lagi dikabarkan saat itu. Sesi berakhir,
  creation terbit (masuk feed bila public) dengan **semua**
  foto timeline: yang terakhir (hasil) dulu, lalu urut dari awal, sesudah foto creation itu sendiri.
  Filenya dipakai bersama timeline, tidak disalin. Daftar feed memuat 8 foto pertama. **Draft** (`cancel/`): creation tetap draft
  (Me → Drafts), dan sejak saat itu sesinya hanya terlihat oleh pembuatnya: tidak di daftar, aktivitas,
  notifikasi, atau lewat tautannya. Yang sedang menonton mendapat halaman "Sudah tidak ada" (`_Shut` di `live_session_page.dart`).
- Daftar: `GET /api/v1/live/?state=now|recent` (yang public dan yang untukku, dan di `now` juga milik sendiri, `queries.on_now`, seperti di
  Beranda: itu jalan kembali ke live yang privat; recent = 24 jam), `live/mine/`,
  `live/{id}/` (public/unlisted, atau milik sendiri; `watching` = jumlah penonton sekarang).
  Untuk penonton satu sesi disusun **sekali per perubahan** (`live/shown.py`, cache 10 detik), lalu dipakai bersama;
  yang berbeda per orang (mengikuti atau tidak) ditambahkan sesudahnya.
- Pembuat bisa menarik kembali satu foto/catatan selama live:
  `DELETE live/{id}/updates/{update_id}/` (filenya ikut dihapus).

### Live untuk pengguna baru

- **Home** dibuka dengan yang sedang live (`live_paper.dart`, `live_now`, paling banyak 5, milikku dulu). Bila tidak
  ada: live orang lain yang **selesai kurang dari 4 jam lalu** (`replay`, `queries.missed`, minimal 3 foto) dan belum
  ditonton di HP ini (`WatchedLives`). Selain itu tidak ada kartu live. Yang sensitif tidak pernah tampil di sini.
- **Follow saat menonton**: tombol di pil nama pembuat, dan setelah stiker pertama satu catatan
  "Hear when they're live again?".
- **Makers to follow** di Feed (`GET feed/authors/suggested/`) hanya selama mengikuti kurang dari 3 orang.
- **Lonceng live** (`LiveBell`, `POST/DELETE feed/authors/{handle}/bell/`): "Remind me when they go live" di
  bawah bio, untuk yang mau tahu kapan seseorang live tanpa mengikutinya. Pengikut sudah mendapat kabar itu,
  jadi loncengnya tidak ada bagi mereka dan dihapus begitu seseorang mulai mengikuti. Diblokir = hilang.
- **Live dari orang baru** (`apps/notifications/discovery.py`): push `discovered_live`, lihat
  [modules.md](modules.md).

### Real time (WebSocket)

- `wss://<api>/ws/live/<id>/?token=<JWT access>` (`apps/live/consumers.py`): siapa yang boleh
  membuka sama dengan `GET live/{id}/`. Pesan hanya dari server, kecil:
  `{"type": "watchers" | "changed" | "ended", "watchers": N}`. Pada `changed`/`ended` app memuat
  ulang sesi lewat REST, jadi aturan siapa melihat apa tetap satu tempat. Tulis tetap lewat REST;
  service live (dan sinyal pemakaian bahan, `apps/live/signals.py`) menyiarkan setelah commit
  (`apps/live/realtime.py`). Penolakan dikirim sebagai kode tutup: **4401** token salah/kedaluwarsa
  (app memperbarui token lalu menyambung lagi), **4404** sesi tidak bisa dibuka.
- Penonton = koneksi selain pembuat, dihitung di cache Redis (`live:watchers:<id>`).
- Stiker saat live: `POST /live/{id}/stickers/` (penonton saja, 90/menit) → `{"type": "sticker",
  "sticker": "so_neat"}` ke semua yang menonton dan pembuatnya; melayang di atas panggung
  (`FlyingStickers`, `ui/stickers.dart`) lalu hilang, tidak disimpan.
- Grup socket lewat Redis (`CHANNEL_LAYERS`, channels-redis), jadi beberapa replika `realtime`
  saling dengar. Produksi: layanan `realtime` (uvicorn, ASGI, port 8001) terpisah dari `api`
  (gunicorn, WSGI), Caddy meneruskan `/ws/*` ke sana (`backend/deploy/`). Dev: `make dev` menjalankan
  ASGI (uvicorn) untuk HTTP dan WebSocket sekaligus.
- App menyambung ulang dengan jeda yang makin panjang (maks. 30 detik) dan tetap memuat ulang
  tiap 30 detik sebagai cadangan.

### Layar live (app)

Satu layar tanpa scroll (`features/live/presentation/`): **panggung** penuh di atas dengan kontrol
melayang (Home, judul, LIVE + durasi, jumlah penonton), kartu **Now** (status), dan **garis waktu
horizontal** (`live_timeline.dart`: tick per menit, jam tiap 5 menit, jarum di tengah, garis
putus-putus di momen lain).

Bagi yang sedang live garis waktunya **berjalan sendiri** (`LiveTimeline.running`): jarumnya "sekarang", di 72% lebar, 12
menit selebar layar. Yang direkam berakhir di jarum itu, dengan titik merah yang berkedip dan lamanya (tanpa jeda) yang
dihitung tiap detik. Tanpa itu rekaman panjang terlihat menabrak tepi layar dan berhenti. Digeser ke kanan untuk melihat
yang lama; 5 detik setelah dilepas ia kembali sendiri. Digambar ulang sekali per detik, tanpa animasi di antaranya,
supaya HP yang sedang merekam tidak tambah panas.

- **Halaman karya hasil live** (`creation_viewer.dart`): layar ini juga halaman detail creation yang
  dibuat live, dari feed, Creations, Live dan notifikasi, bagi pembuatnya juga. Setelah Finish layar
  pembuat berubah jadi halaman ini. Prosesnya nilai jualnya, jadi panggung dan garis waktu selalu
  langsung terlihat, tidak pernah di layar kedua. Isinya: deskripsi + hashtag (ketuk: lengkap),
  like/collect/link, dan grid ringkasan **Tools · Materials · Photos · Notes** (`summary.dart`); tiap
  kotak membuka daftarnya, memilih satu membawanya ke panggung. Pembuat punya ikon pensil ke halaman
  kelola, orang lain menu ⋯.
- **Halaman karya yang tidak dibuat live** (`creation_detail.dart`): gaya langkah seperti detail
  material dan tool: **Photos** (deretan foto kecil di atas, lalu cetakan besar + caption), **Materials** (kartu stiker per bahan/alat),
  **About** (catatan, hashtag, pembuat). Like/collect/link ada di bawah pada semua langkah. Cap
  Public/Private dan tombol Edit hanya untuk pembuatnya; foto sensitif buram sampai diketuk.
  `creation_page.dart` memilih satu dari dua gaya ini.
- Foto yang dihapus dari creation ikut hilang dari garis waktu (catatannya tetap); foto yang
  ditambahkan ke creation sesudahnya ikut tampil di akhir sesi.
- **Penonton**: panggung berasio 3:4 seperti fotonya (lebih pendek hanya bila layarnya tak muat;
  foto tegak memenuhi panggung, foto persegi/mendatar tampil utuh; garis waktu mengisi sisa layar) dan menampilkan satu momen (foto, catatan berhuruf besar, atau bahan
  yang dipakai); geser atau ‹ › untuk pindah, ketuk penanda di garis waktu. Momen baru masuk
  sendiri bila sedang di momen terbaru; bila sedang melihat yang lama, muncul **Back to live · N
  newer**.
- **Keyboard terbuka** (Text, cari Material): panggung memakai semua ruang di atas keyboard; status dan
  garis waktu kembali setelah keyboard ditutup atau catatan terkirim.
- **Pembuat**: panggung jadi kanvas dengan mode melayang di dalam bingkai (`live_maker.dart`):
  **Camera** (foto otomatis tiap 30 s/1/2/5 menit, langsung terkirim, Pause, ambil sekarang,
  layar tetap menyala; tanpa kamera: pilih foto), **Text** (catatan besar, tidak sampai ke tepi
  kanan), **Material** (bahan/alat hobi ini yang bisa dipakai: "Use 1" langsung tercatat).
  Tombol mode ada di kolom kiri, sejajar dan seukuran dengan Home; isi tiap mode dimulai setelah
  kolom itu (`makerRail`). Kamera: jendela bidik selebar kartu material, 3:4 tegak (bentuk foto
  potret) bila muat; pilihan jeda dan tombol Pause, rana, foto terakhir ada di bawahnya bila ada
  ruang (di HP pendek: melayang di bawah preview). Panggung pembuat setinggi kamera di semua mode
  (`makerStageHeight`): bar, status dan garis waktu menempel di bawahnya dan tidak bergeser saat
  pindah mode; garis waktu mengisi sisa layar (tick ikut memanjang), jadi layar selalu penuh.
  Mode Text bisa diisi dengan suara (`speech_input.dart`, paket `speech_to_text`): mikrofon di kiri
  **Post note**, pilihan bahasa ucapan di sebelahnya. Kata yang terdengar masuk ke catatan untuk
  dibaca dan dikoreksi; tidak ada yang terkirim sebelum Post note. Pengenalan suara memakai layanan
  perangkat atau browser (suara bisa diproses di server Google/Apple), bukan server snailog.
  Mode Material punya kolom cari (nama, catatan, `#hashtag`; dicari di server) untuk koleksi besar.
  Di bawah panggung: **bar aksi terakhir** (`live_moments.dart`; foto, catatan, atau bahan yang
  terakhir ditambahkan, dengan Remove/Undo, tanpa toast yang menutupi garis waktu) dan ikon daftar
  yang membuka **This session**: Photos · Notes · Materials untuk meninjau dan menarik kembali
  apa saja (terbuka di tab yang sesuai mode kanvas: Camera → Photos, Text → Notes, Material →
  Materials). Lalu kartu **Status** (dilihat penonton, bisa diubah; paling panjang 140 huruf, tampil dua baris
  lalu elipsis, utuh saat diubah atau saat penonton menyentuhnya) dan garis waktu. Tingginya tetap, dan garis waktu
  selalu punya tempat untuk pita suara (`TimelineCard.bareAtLeast`), juga di HP kecil.
  **Finish** membuka pilihan siapa yang melihatnya, atau simpan sebagai draf. Begitu dipilih, suara, video, dan kamera langsung
  berhenti, sebelum apa pun dikirim. Panggungnya diganti `finishing.dart`: persen dan "N dari M momen terkirim", sampai
  karyanya tampil. "Tidak usah ditunggu", keluar dari halaman, atau pindah aplikasi menaruh Finish di antrean di belakang
  momen yang tersisa (`LiveActions.finish(later:)`), jadi tetap terbit walau aplikasi ditutup.

### Tanpa koneksi

Foto dan catatan live masuk antrean di perangkat dulu (`live_outbox.dart`: file di folder app, atau
memori di browser), lalu dikirim satu per satu sesuai urutan. Tanpa koneksi, atau bila server sibuk,
antrean dicoba lagi sendiri (3-30 detik), juga setelah app dibuka ulang; bar aksi terakhir menulis
"No connection · N kept, sent later". `client_id` membuat kiriman ulang tidak pernah dobel, `taken_at`
menjaga jam aslinya (dibatasi antara mulai sesi dan sekarang). Fotonya langsung ke storage
([collection.md](collection.md#foto)), diolah sekali walau dikirim berkali-kali. Yang menunggu sudah tampil di garis waktu (`live_waiting.dart`). Yang sudah
terkirim tetap di situ (`Outbox.sent`) sampai sesinya dimuat ulang, supaya garis waktunya tidak mundur lalu maju lagi. Finish atau
akhiri saat offline: di HP langsung selesai, dan server diberi tahu setelah antreannya kosong. Yang ditolak server
(mis. sesi sudah berakhir) tetap ada dengan alasannya, untuk dicoba lagi atau dibuang di halaman "Tanpa internet".
Antreannya per akun: keluar akun tidak membuang apa pun, dan akun lain di HP yang sama tidak mengirimnya. Selebihnya
seperti di [Selain koleksi](collection.md#selain-koleksi).

## Wishlist

Material/tool berstatus `wanted`: belum dimiliki, tidak bisa dipakai di karya. Mencatat
pembelian ("I bought it") otomatis menjadikannya `active` dan stoknya bertambah.

## Hapus akun

Ikut menghapus profil & avatar, like/collect/hide/report/block, sesi live & foto timeline.
