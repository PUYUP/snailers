# Siapa yang melihat, orang pilihan, dan mencari orang

Sejak 1.3.0. Backend: `apps/people` (`rules.py`, `queries.py`, `services.py`). App: `features/people`.

## Lima pilihan

Sama persis untuk jurnal fisik, live-nya, dan halaman jurnal digital atau planner (`Item.MADE`), dari yang paling
sedikit:

| `visibility` | Di app | Siapa | Muncul di daftar Live, *Mengikuti*, dan halaman pembuatnya | Halaman web |
|---|---|---|---|---|
| `private` (awal) | Privat | pembuatnya | hanya baginya | tidak ada |
| `selected` | Orang pilihan | yang dipilih atau diizinkan masuk | bagi mereka | nama pembuat dan tombol ke app (`collection/door.html`) |
| `followers` | Pengikut | semua pengikut | bagi mereka | sama |
| `unlisted` | Lewat link | siapa saja yang punya link | tidak | ada, `noindex` |
| `public` | Publik | semua orang | ya | ada |

- Bahan dan alat tetap punya tiga pilihan: server menolak dua yang baru (`ONLY_CREATIONS_CHOOSE`).
- **Satu tempat yang tahu aturannya**: `rules.py`. `open_to` (yang datang lewat link), `shown_to` (yang ditemukan di
  daftar), `may_see` (dari orang-orang ini, siapa yang boleh; untuk komentar dan sebutan), `to_tell` (siapa yang
  dikabari). Query baru yang menampilkan karya orang lain memakai salah satunya, bukan `visibility` langsung.
- **Pengikut bukan pagar**: siapa pun bisa mengikuti tanpa izin. App mengatakannya di pilihan itu.
- Sebelum yang melihat bertambah banyak atau ada yang tidak bisa lagi: ditanya dulu (`sureOfSight`).

## Orang pilihan

- `Guest(item, person, state)`: `in` (boleh), `asked` (minta izin), `out` (ditolak atau dikeluarkan; tidak bisa minta
  lagi, tetapi bisa ditambahkan pembuatnya). Paling banyak 500 orang per karya.
- Hasil live untuk orang yang sama, kecuali diubah saat selesai: daftarnya milik karyanya, bukan milik sesinya.
- Yang dipilih dikabari (`invited_live`, `invited`) begitu ada yang bisa dilihat. Yang minta izin:
  pembuatnya dikabari (`asked_in`, di bawah sakelar Live).
- **Selama live** angka yang minta izin ada di bilah atas panggung (`_Watching` di `live_stage.dart`), di samping jumlah
  penonton, tidak pernah di atas halamannya. Tap → `GuestsSheet`.
- Dikeluarkan saat menonton: soketnya ditutup (`realtime.look_again` → 4404) dan layarnya menjadi pintu.
- Karyanya tidak lagi `selected`: daftarnya tetap disimpan, dan berlaku lagi bila kembali.

**Pintu** (`people/door/<id karya atau live>/`, `DoorPage`): yang terlihat oleh orang yang belum boleh. Hanya nama pembuat dan
bahwa itu untuk orang pilihan atau pengikut; tidak ada judul, foto, atau jumlah. Yang privat, ditarik, atau ada blokir di
antaranya: 404, seolah tidak ada. Selama menunggu app bertanya tiap 5 detik dan terbuka sendiri.

## Halaman jurnal digital

- Pemilihnya sama (`VisibilityPicker`, `ChosenPeople`): saat halaman baru dimulai, dari titik tiga, dan tandanya di bilah
  atas kanvas. Ukurannya satu kiriman: halaman yang ikut di dalamnya terlihat oleh orang yang sama.
- Pilihannya disimpan bersama halamannya (`Post.sight`, `Post.people` di app dan di `apps/journal`), lalu server
  menerapkannya ke `Item`-nya begitu halaman ditampilkan (`showing.show`). Yang dikirim: publik `{"public": true}`,
  selain itu `{"sight": "selected"}` tanpa `public`. App lama membacanya sebagai privat, tidak pernah sebaliknya.
- Setelah tampil, daftar di server yang berlaku (`people/guests/`), karena ada yang diizinkan masuk sendiri.
  `Post.people` hanya dipakai untuk **bedanya**: siapa yang ditambah atau dikeluarkan sejak kiriman sebelumnya
  (`showing._choose`). Yang sudah diizinkan masuk tidak hilang karena halamannya diubah.
- Tanpa koneksi, atau sebelum halamannya sampai di server: daftar yang kupilih sendiri yang tampil dan bisa diubah.
- Tantangan mingguan hanya ditawarkan untuk yang publik.

## Grup

`Circle` ("Klub jurnal Sabtu"): orang-orang yang dipilih sekaligus. Paling banyak 50 grup, 200 orang per grup. Grup hanya
jalan pintas: menambahkannya menyalin orangnya, jadi mengubah atau menghapus grup tidak mengubah siapa yang sudah boleh
melihat. Orang di dalamnya tidak diberi tahu dan tidak melihatnya.

## Mencari orang

Feed → kaca pembesar: **Orang** dan **Hashtag** (`search_page.dart`, `GET people/?q=`).

- Lewat sebagian nama atau username. Yang belum pernah membagikan apa pun ke publik hanya ditemukan lewat username yang
  utuh, kecuali salah satunya mengikuti yang lain.
- Email tidak pernah bisa dicari. Yang saling terhalang blokir tidak saling menemukan; blokir juga menghapus dari daftar
  tamu dan grup (`services.part`).
- Tanpa kata: orang yang kukenal (kuikuti atau mengikutiku).
- Dibatasi per menit (`FindThrottle`), supaya daftar penggunanya tidak bisa disalin.

## API

| | |
|---|---|
| `GET people/` (`?q=&limit=&offset=`) | cari orang |
| `GET/POST people/circles/`, `GET/PATCH/DELETE people/circles/<id>/` | grupku; `name`, `add`, `take_off` (username) |
| `GET/PATCH people/guests/<karya>/` (`?q=&offset=`) | siapa yang boleh dan siapa yang minta izin; `add`, `add_all`, `take_off` |
| `GET/POST/DELETE people/door/<id>/` | pintunya; minta izin masuk; batal minta |
| `POST live/`, `POST collection/items/` dengan `guests` | langsung dengan orang pilihannya |

**Tanpa koneksi**: memilih orang, mengubah grup, dan minta izin disimpan di HP dan dikirim kemudian (`ErrandKind.guests`,
`circle`, `ask`); yang terakhir dikatakan tentang seseorang yang berlaku (`ErrandRules.chosen`).
