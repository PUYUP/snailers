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
| Stempel dari foto | 2 (boleh dihapus, lalu diganti) | tanpa batas |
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
  Selama mencari dan memotong ada animasinya (`cut_moves.dart`); diketuk berarti dilewati.
- Foto utuh (`Photo`) disimpan sebagai file aslinya, `sticker_photo_….png` (isinya biasanya JPEG).
  Potongan dan gayanya hanya angka, jadi selalu bisa diubah lagi. Di layar paling besar 1400 titik,
  dan foto halaman lain dilepas dari memori.
- Urutan layar: kartu di home (`journal_paper.dart`: tiga halaman terakhir dan jalan pintas) → rak buku
  → halaman satu buku (kosong di depan, terbaru di akhir) → kanvas. Koleksi (`/canvas/things`) dan
  pembuatan stiker, stempel, kertas, washi (`makers.dart`) bisa dibuka tanpa membuka halaman.
- Halaman kecil (`thumbs.dart`) disimpan sebagai `thumb_<halaman>_<waktu ubah>.png` dan digambar satu per
  satu, hanya bila halamannya berubah. `Shelf.open()` memberi satu rak yang sama untuk semua layar.
- Halaman terakhir yang masih kosong tidak ikut di daftar: "Halaman baru" membuka yang itu.
- Stempel langsung terpilih setelah ditempel, jadi sentuhan berikutnya mengubahnya, bukan menempel
  lagi. Stempel dari foto (`stamp_page.dart`): tinta dikenali dari yang lebih gelap daripada kertas di
  sekitarnya; yang disimpan hanya bentuk tintanya, sehingga warnanya bebas. Untuk benda (koin, daun)
  ada "Potong benda": memakai pemotong stiker tanpa tepi putih, lalu tepi dan reliefnya jadi tinta.
- Warna buatan sendiri (`colour_sheet.dart`, `ownColours`) ada di depan setiap deretan warna, yang
  terbaru dulu, paling banyak 30. Ditahan berarti diubah atau dihapus.
- Sampul buku (`Cover` di `shelf.dart`, halamannya `book_page.dart`): warna, foto atau motif, stiker,
  dan label nama. Halaman yang sama untuk buku baru dan mengubah; ukuran buku tidak bisa diubah lagi.
  Foto disimpan dua kali: yang terlihat di sampul dan aslinya, supaya posisinya bisa digeser lagi.
  Keduanya dihapus saat sampul diganti.
  Hiasannya halaman tersendiri (`Book.front`, `CanvasPage(cover: …)`) di editor yang sama; tidak dihitung
  sebagai halaman buku, tetapi washi di situ tetap terpakai. Latar sampul digambar `cover.dart`.
  Label nama hilang sendiri selama sampul dihias (`Book.showsName`), kecuali dinyalakan lewat sakelarnya.
- PRO di kanvas selalu lewat `canvasProProvider`. Dengan `CANVAS_AS_FREE` batasnya terasa, kecuali untuk
  yang benar-benar berlangganan; "Trying out as" di lembar kertas mengalahkan keduanya.
- Kolom hashtag (`tag_spot.dart`) ada di pembuatan stiker, stempel, kertas, dan washi; bentuknya sama
  dengan form karya (`TagStickers`). Hashtag yang pernah dipakai tinggal diketuk.
- Hashtag stiker, stempel, dan washi ada di `shelf.json` (`tags`); milik washi diawali `washi:`,
  stempel `stamp:`, dan kertas `paper:`, karena semuanya bisa punya id yang sama.

## Sebelum dirilis

- [ ] **Cadangan.** Jurnal hilang bila app dihapus atau HP berganti. Putuskan: disimpan di server,
      atau bisa diekspor. Setidaknya harus dikatakan di app.
- [ ] File foto yang sudah dilepas dari halaman tetap ada di HP; belum ada yang membersihkannya.
- [ ] Diuji di iPhone sungguhan; pemotongnya baru dicoba di Mac.
- [ ] Terjemahan selain Indonesia ditulis mesin dan belum dibaca penutur aslinya.
- [ ] Teks di bawah masuk ke situs, bersamaan dengan versi app yang memilikinya.
- [ ] `JOURNAL_CANVAS=true` di build toko, tanpa `CANVAS_AS_FREE`.

### Draf halaman depan

> **A journal page, made with your fingers.** Pull washi off the roll and tear it. Turn a photo into a
> sticker: your phone cuts it out by itself. Dab ink with a sponge, stamp the date, write in the font
> you like. Or put a whole photo on it, as a print, a polaroid or under a strip of tape.

### Draf halaman bantuan

> **How do I move something on the page?** Tap it, then drag it. Tap beside it when you're done. Until
> you tap something, dragging only moves the page.
>
> **How do I put a photo on the page?** Under Stickers, tap Photo and take one or pick one. Then
> choose how it looks. With Cut out you make a sticker of what's in the photo instead.
>
> **I found something nice, but I have no time to decorate.** Tap Sticker, Ink stamp or Paper on the
> home page and take the photo. It's kept in your collection until you need it.
>
> **Can I change the cover of my journal?** Yes. Hold the book, or open it and tap the pencil. Pick a
> colour, a photo or a pattern. Tap Decorate like a page to put stickers, washi and words on it.
>
> **How do I find a sticker among so many?** Tap See more and pick a kind at the top. Hold a sticker
> or a roll of washi to give it a hashtag of your own.
>
> **Can I use a stamp I have on paper?** Yes. Pick Ink stamp among the pens, tap Make and photograph
> its print. Only the ink stays, and you can stamp it in any colour. For a thing, like a coin or a
> leaf, tap Cut out the thing: the stamp gets its shape.
>
> **Why did my washi run out?** Two kinds never do. Every other roll has 2 metres. With PRO, none of
> them runs out.
>
> **Where is my journal kept?** Only on your phone. It isn't uploaded, and nobody else can see it. If
> you delete the app, it's gone.

### Draf kebijakan privasi

> **Journal pages.** The pages you decorate, the photos on them, and the stickers and paper you make from photos, are kept
> only on your phone. We don't receive them. Things are cut out of photos on the phone itself; on
> Android, Google Play services downloads the model for that once.
>
> **Fonts.** The first time you pick a font, the app downloads it from Google Fonts. Google then sees
> your IP address and which font was asked for.
