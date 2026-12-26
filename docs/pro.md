# snailog PRO

Backend: `apps/pro` (siapa anggota dan apa haknya). Pembayaran belum ada.

## Sakelar

`PRO_ON_SALE` (env, default mati). **Mati: semua orang mendapat semuanya**, tidak ada batas, video
tetap berlogo. Nyalakan hanya setelah halaman PRO dan pembayaran ada di versi app yang dipakai orang;
kalau tidak, orang tertahan tanpa bisa membeli. Setelah mengubahnya di server: `./deploy.sh build`.

Anggota = `Membership.until` masih di depan. Bisa diberikan lewat admin (mis. akun penguji Google Play).

## Hak

| | Gratis | PRO |
|---|---|---|
| Video sesi live | 2 sebulan, berlogo snailog | 30 sebulan, tanpa logo |
| Statistik | semua, kecuali → | + belanja per toko, biaya tiap creation |

Creation, foto, material, tool dan live selalu tanpa batas.

## Hitungan video

- `live.VideoUse`: satu baris per **sesi** yang jadi video, dicatat saat videonya jadi. Dibuat ulang
  (nama atau caption berubah, atau baru jadi anggota) tidak dihitung lagi. Gagal tidak dihitung.
- Yang sedang dibuat ikut dihitung, supaya meminta beberapa sekaligus tidak melewati batas.
- Menghapus creation tidak mengembalikan jatah. Bulan mengikuti UTC.
- Habis: `POST /live/{id}/video/` menjawab **402**; `GET /live/videos/` memberi `limit` (null: tanpa
  batas), `used`, `pro_limit`, `renews_at`, `made`. App menampilkan `videos_used_up.dart`.
- PRO berakhir: video tanpa logo yang sudah jadi tetap seperti itu.
