# snailog PRO

Backend: `apps/pro` (siapa anggota dan apa haknya). App: `features/pro`. Pembayaran lewat Google
Play, dibaca oleh RevenueCat.

## Sakelar

`PRO_ON_SALE` (env, default mati). **Mati: semua orang mendapat semuanya**, tidak ada batas, video
tetap berlogo. Nyalakan hanya setelah halaman PRO dan pembayaran ada di versi app yang dipakai orang;
kalau tidak, orang tertahan tanpa bisa membeli. Setelah mengubahnya di server: `./deploy.sh build`.

`SOUND_ON_SALE` (env, default mati): tingkat **PRO + Rekaman** ditawarkan. Mati: tidak disebut di mana pun, kecuali kepada yang
sudah memilikinya. Hanya berarti bila `PRO_ON_SALE` menyala.

Anggota = `Membership.until` masih di depan. Bisa diberikan lewat admin (mis. akun penguji Google Play).

## Hak

| | Gratis | PRO |
|---|---|---|
| Cuplikan suara dibagikan | 2 karya sebulan | tanpa batas ([rincian](sound.md#dibagikan)) |
| Video sesi live | 2 sebulan, berlogo snailog | 30 sebulan, tanpa logo |
| Statistik | semua, kecuali → | + belanja per toko, biaya tiap creation, pilih tanggal bebas |
| Gaya gambar share | Washi | semua |
| Warna app | Honey | semua, dan campuran sendiri |
| Washi packs | Everyday dan Café, plus pack sebuah momen selama hari-harinya | semua (28) |
| Buku jurnal | pilih isi dan lihat semua halamannya | + unduh PDF |
| Jurnal digital | halaman tanpa batas; washi, stempel, kertas, dan perangko terbatas | tanpa batas, + kerangka sendiri, statistik lengkap, dan unduh PDF ([rincian](journal-canvas.md#hak)) |

Creation, foto, material, tool dan live selalu tanpa batas.

## PRO + Rekaman

Satu langganan, dua tingkat: semua yang ada di PRO, ditambah rekaman utuh.

| | PRO | PRO + Rekaman |
|---|---|---|
| Rekaman utuh | di HP yang merekam | + di cloud, sampai 500 jam, di semua HP |
| Yang didengar orang lain | cuplikan tiap langkah | + sesi utuh |

- Haknya `Membership.sound_until`, terpisah dari `until`. `plans.keeps_sound()` memeriksanya di server. Hadiah: isi keduanya di
  admin dengan `store` kosong.
- Berakhir: yang sudah di cloud tetap bisa diputar, diunduh, dan dihapus ([rincian](sound.md#di-cloud)).
- Pindah dari PRO di Google Play mengganti langganannya; sisa waktunya diperhitungkan (`withTimeProration`).

## Washi packs

- Pack melekat pada creation (`Item.pack`, kosong = Everyday) dan terlihat oleh semua orang, juga
  setelah PRO berakhir. Pack app sendiri disimpan di HP dan hanya jadi pilihan awal creation baru.
- Server hanya menyimpan namanya, tidak memeriksa haknya; kuncinya di app (`packOpenProvider`),
  sama seperti warna dan gaya share.
- Pack baru: gambar motifnya di `ui/packs/motifs.dart`, daftarkan di `WashiPack.all`, dan kalau
  punya hari sendiri tambahkan di `ui/packs/moments.dart`. Id tidak boleh diganti. App versi lama
  menampilkan pack yang belum dikenal sebagai Everyday.
- Tanggal yang mengikuti bulan (Imlek, Ramadan, Eid, Diwali) ada sampai 2030: tambah sebelum itu.
- Tanpa teks, tokoh atau simbol suci, dan tanpa merek.

## Buku jurnal

- `GET /api/v1/stats/book/?start&end` memberi semua creation yang selesai pada hari-hari itu
  (paling lama setahun), termasuk yang private. Tidak pernah memuat harga atau toko.
- App yang menata halamannya (`features/book/book_pages.dart`) dan membuat PDF-nya di perangkat
  (`book_maker.dart`): tiap halaman digambar jadi satu JPEG 1500 × 2130 dalam A5, jadi yang dicetak
  sama dengan yang dilihat. Ditulis langsung ke berkas sementara, bukan ditampung di memori.
- Foto yang gagal dimuat menghentikan pembuatan; buku tidak pernah jadi dengan foto kosong.
- Hanya "Download PDF" yang dikunci, di app saja.

## Hitungan video

- `live.VideoUse`: satu baris per **sesi** yang jadi video, dicatat saat videonya jadi. Dibuat ulang
  (nama atau caption berubah, atau baru jadi anggota) tidak dihitung lagi. Gagal tidak dihitung.
- Yang sedang dibuat ikut dihitung, supaya meminta beberapa sekaligus tidak melewati batas.
- Menghapus creation tidak mengembalikan jatah. Bulan mengikuti UTC.
- Habis: `POST /live/{id}/video/` menjawab **402**; `GET /live/videos/` memberi `limit` (null: tanpa
  batas), `used`, `pro_limit`, `renews_at`, `made`. App menampilkan `videos_used_up.dart`.
- PRO berakhir: video tanpa logo yang sudah jadi tetap seperti itu.

Warna, gaya share dan "Pick" dikunci di app saja (`hasEverythingProvider`); video, toko dan biaya
di server. PRO berakhir: warna kembali ke Honey, pilihan lama diingat dan kembali bila berlangganan
lagi. Tidak ada isi yang hilang.

## Pembayaran

```
app ──beli──▶ Google Play ──▶ RevenueCat ──event──▶ POST /api/v1/pro/events/
 └──────── POST /api/v1/pro/refresh/ ──▶ server ──GET /v1/subscribers/{id}──▶ RevenueCat
```

- Status anggota ada di server kita (`Membership`); RevenueCat hanya ditanya. Event hanya memberi
  tahu **siapa** yang harus ditanyakan lagi, jadi jenis, urutan dan pengulangannya tidak penting.
- RevenueCat mengenal orang lewat `User.id` saja. Jangan pernah mengirim nama atau email.
- App baru menghubungi RevenueCat saat halaman PRO dibuka (atau bila pernah membeli di perangkat itu,
  supaya pembayaran yang tertunda, mis. tunai di minimarket, bisa diselesaikan).
- `apps.pro.tasks.check_ended` (tiap jam) menanyakan lagi yang seharusnya sudah diperpanjang.
  Perpanjangan boleh terlambat 6 jam sebelum hak PRO dicabut.
- Hadiah dari kita: baris `Membership` di admin dengan `store` kosong; tidak diubah oleh toko.
- Hapus akun: data di RevenueCat ikut dihapus, tetapi langganan **tidak** berhenti di Google Play;
  app mengatakannya sebelum menghapus.

## Menyiapkan

1. Play Console: profil pembayaran, lalu unggah `.aab` (berisi izin billing) ke Internal testing.
2. Play Console → Monetize → Subscriptions: satu langganan `snailog_pro` dengan dua base plan,
   `yearly` dan `monthly` (nama itu menentukan "Plan" di app), dan offer uji coba 7 hari untuk
   pelanggan baru di `yearly`.
3. RevenueCat: project, app Google Play `com.snailog.journal`, service credentials dari Google
   (bisa perlu sampai 36 jam), Google developer notifications.
4. RevenueCat: impor kedua produk, entitlement **`pro`** berisi keduanya, offering *default* dengan
   paket **Annual** dan **Monthly**.
5. RevenueCat → API keys: kunci publik Android → `REVENUECAT_ANDROID_KEY` di
   `mobile/apps/journal/env/prod.json`; secret key (v1) → `REVENUECAT_SECRET_KEY` di `.env` server.
6. RevenueCat → Webhooks: `https://api.snailog.com/api/v1/pro/events/`, Authorization = isi
   `REVENUECAT_WEBHOOK_AUTH` (`openssl rand -hex 32`).
7. `./deploy.sh build`, `./deploy.sh check` (baris PRO), pasang app dari Internal testing, beli dengan
   akun *license tester*. Halaman PRO baru terlihat setelah `PRO_ON_SALE=true`; pengguna lain ikut
   memakai paket gratis sejak saat itu, jadi uji sebelum app dibuka untuk umum.

PRO + Rekaman, setelah PRO berjalan:

1. Play Console → Subscriptions: langganan kedua `snailog_pro_rec` dengan base plan `yearly` dan `monthly`, dan offer
   uji coba 7 hari untuk pelanggan baru di `yearly` saja.
2. RevenueCat: impor kedua produknya. Entitlement baru **`pro_rec`** berisi keduanya, dan tambahkan keduanya ke `pro` juga.
3. RevenueCat: offering baru dengan id **`rec`**, paket **Annual** dan **Monthly**. Offering *default* tidak berubah.
4. R2: aturan untuk `sound/kept/` dan `video/kept/` ([langkah 5](deployment.md#photos-cloudflare-r2)).
5. `SOUND_ON_SALE=true` di `.env` server, lalu `./deploy.sh build` dan `./deploy.sh check`. Nyalakan hanya setelah versi app
   yang punya rekaman suara dipakai orang.
