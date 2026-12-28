# Jurnal digital (kanvas)

App: `snailog_core/lib/src/features/canvas`. Tidak memakai server: semuanya ada di HP, di folder
dokumen app (`journal_canvas/`).

## Sakelar

| `--dart-define` | Guna |
|---|---|
| `JOURNAL_CANVAS=true` | Fiturnya ada. Bawaannya mati, jadi versi toko belum memilikinya. |
| `CANVAS_AS_FREE=true` | Versi percobaan: batas gratis terasa, ada pilihan Gratis/PRO di lembar kertas, dan lama gambar dicatat. |

Catatan kelancaran di versi percobaan: `adb logcat | grep canvas`. `canvas ms` adalah ringkasan tiap
120 gambar; `canvas slow` adalah satu gambar yang lebih dari 60 ms, beserta apa yang sedang digambar.

## Hak

| | Gratis | PRO |
|---|---|---|
| Washi | dua jenis tanpa batas, lainnya 2 m sekali | tidak pernah habis |
| Halaman | 20, dari semua buku | tanpa batas |
| Washi buatan sendiri | 2 | tanpa batas |
| Kertas dari foto | 2 | tanpa batas |
| Kerangka buatan sendiri | – | ya |

Angkanya di `CanvasLimits` (`shelf.dart`). Yang sudah dibuat tetap ada setelah PRO berakhir.

## Cara kerja

- Ukuran dalam milimeter kertas. Benda tidak pernah diubah di tempat; memindahkannya membuat benda
  baru, sehingga urungkan cukup menyimpan daftar lama.
- Halaman disimpan sebagai gambar (`PagePicture`). Bila satu benda berubah, hanya bagiannya yang
  digambar ulang. Hindari `MaskFilter.blur` per benda: mahal di HP.
- Halaman yang dibuka selalu mulai dari Geser. Ketukan memilih benda dan mengeluarkan alatnya;
  ketukan di tempat kosong kembali ke Geser.
- Memotong benda dari foto: ML Kit di Android (`ThingsInPhoto.kt`), Vision di iOS 17 ke atas
  (`ThingsInPhoto.swift`), selain itu dilingkari dengan jari. Fotonya tidak keluar dari HP.

## Sebelum dirilis

- [ ] **Cadangan.** Jurnal hilang bila app dihapus atau HP berganti. Putuskan: disimpan di server,
      atau bisa diekspor. Setidaknya harus dikatakan di app.
- [ ] Diuji di iPhone sungguhan; pemotongnya baru dicoba di Mac.
- [ ] Terjemahan selain Indonesia ditulis mesin dan belum dibaca penutur aslinya.
- [ ] Teks di bawah masuk ke situs, bersamaan dengan versi app yang memilikinya.
- [ ] `JOURNAL_CANVAS=true` di build toko, tanpa `CANVAS_AS_FREE`.

### Draf halaman depan

> **A journal page, made with your fingers.** Pull washi off the roll and tear it. Turn a photo into a
> sticker: your phone cuts it out by itself. Dab ink with a sponge, stamp the date, write in the font
> you like.

### Draf halaman bantuan

> **How do I move something on the page?** Tap it, then drag it. Tap beside it when you're done. Until
> you tap something, dragging only moves the page.
>
> **Why did my washi run out?** Two kinds never do. Every other roll has 2 metres. With PRO, none of
> them runs out.
>
> **Where is my journal kept?** Only on your phone. It isn't uploaded, and nobody else can see it. If
> you delete the app, it's gone.

### Draf kebijakan privasi

> **Journal pages.** The pages you decorate, and the stickers and paper you make from photos, are kept
> only on your phone. We don't receive them. Things are cut out of photos on the phone itself; on
> Android, Google Play services downloads the model for that once.
>
> **Fonts.** The first time you pick a font, the app downloads it from Google Fonts. Google then sees
> your IP address and which font was asked for.
