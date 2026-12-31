# Auth

- **django-allauth headless**, client `app`, strategi **JWT** (RS256). Access token 5 menit,
  refresh token 180 hari (`JWT_REFRESH_TOKEN_DAYS`), jadi yang membuka app sekali dalam setengah tahun
  tetap masuk. Validasi stateless: tidak ada sesi yang dicari per request, hanya akunnya sendiri.
- Refresh token diganti tiap dipakai (`PhoneTokenStrategy` di `apps/users/tokens.py`). Yang lama
  **tetap berlaku sampai yang baru dipakai**: jawaban yang hilang di jalan (sinyal putus, app
  ditidurkan HP) tidak membuat orang keluar sendiri. Paling banyak 5 token yang belum terpakai per sesi.
- Sesi ada di database, bukan di Redis, supaya Redis yang kosong tidak mengeluarkan semua orang. Yang
  sudah lewat dihapus tiap malam (`apps.users.tasks.clear_sessions`).
- Login hanya dengan email. Verifikasi email dan reset password memakai **kode**, jadi tidak perlu
  deep link.
- Satu token berlaku untuk semua endpoint (`AccountAuthentication`, di atas milik allauth). Akun yang dihapus
  atau ditangguhkan langsung ditolak (401), juga selama token lamanya masih berlaku; WebSocket sama.
- Batas percobaan masuk dihitung per alamat orangnya, bukan per alamat Caddy: `DJANGO_PROXIES` (bawaan 1) =
  berapa proxy di depan Django. Kalau nanti ditambah satu lagi (mis. Cloudflare "proxied"), naikkan jadi 2.
  Terlalu besar = orang bisa memalsukan alamatnya, terlalu kecil = semua orang berbagi satu batas.
  Halaman masuk admin punya batas sendiri (`apps/users/admin_login.py`): 10 kali salah per alamat dan
  20 per akun dalam 15 menit.
- Flutter: `FreshTokens` memperbarui token **sebelum** kedaluwarsa, sekali untuk semua request yang sedang menunggu,
  dan menyesuaikan diri dengan jam HP yang salah. `AuthInterceptor` menyisipkannya; kalau server tetap menjawab
  401, token diperbarui dan request diulang sekali. Kalau refresh ditolak, user
  di-logout. Kalau sedang offline, user **tidak** di-logout. Token disimpan di Keychain/Keystore
  dan tidak ikut cadangan Android (`allowBackup=false`): kuncinya tidak ikut pindah ke HP lain.

## Lupa password

Alur di app (`ResetPasswordPage`, route `/reset-password`, link "Forgot password?" di halaman Sign in):

1. `POST auth/password/request` dengan email → 401 + `session_token` (flow `password_reset_by_code`);
   email berisi kode dikirim. Email yang tidak terdaftar dijawab sama persis, jadi tidak bocor
   akun mana yang ada.
2. `GET auth/password/reset` dengan `X-Password-Reset-Key: <kode>` → memvalidasi kode (sekaligus
   menandai email terverifikasi). Kode berlaku 3 menit, maksimal 3 kali salah; setelah itu 409 dan
   user harus minta kode baru.
3. `POST auth/password/reset` dengan kode + password baru → 200 + JWT: user langsung login
   (`ACCOUNT_LOGIN_ON_PASSWORD_RESET = True`).

allauth 65.22 error 500 di langkah 2/3 untuk email yang tidak terdaftar. Ini ditambal oleh
`apps/users/api/auth_views.py` (dipasang sebelum URL allauth di `config/urls.py`); cek lagi saat upgrade allauth.

## Continue with Google

Lewat allauth headless juga: `POST auth/provider/token` (`provider: google`, `process: login`).
HP meminta **ID token** ke Google (paket `google_sign_in`), allauth memeriksa tanda tangan, masa
berlaku, dan bahwa token itu dibuat untuk client kita. Tidak ada client secret.

- Email yang sudah punya akun (dan diverifikasi Google) → masuk ke akun itu, lalu tersambung.
  Kalau akun itu belum pernah memverifikasi emailnya, password lamanya dihapus: pembuatnya belum
  pernah membuktikan email itu miliknya.
- Yang disimpan hanya email dan nomor akun Google. Nama asli tidak diambil karena nama di snailog
  bersifat publik.
- Akun tanpa password (`has_password: false` di `users/me`) menghapus akun dengan mengetik emailnya.
- Tombol hanya muncul di Android, dan hanya kalau build punya `GOOGLE_CLIENT_ID`. Untuk iOS nanti
  perlu client iOS sendiri, dan App Store meminta Sign in with Apple di sebelahnya.

Menyiapkannya, sekali saja, di Firebase console (project `snailog-app`):

1. **Authentication → Sign-in method → Google → Enable**, isi email dukungan, simpan. Buka lagi
   bagian itu: **Web SDK configuration → Web client ID** adalah `GOOGLE_CLIENT_ID`.
2. **Project settings → Your apps → Android (`com.snailog.journal`) → Add fingerprint**: SHA-1 dari
   setiap kunci yang menandatangani app. Kunci debug laptop, kunci upload (`make upload-key`), dan
   **App signing key** dari Play Console (Test and release → App integrity). Tanpa yang terakhir,
   login gagal hanya untuk app yang dipasang dari Play Store.
3. Google Cloud console → **Google Auth Platform → Branding / Audience**: nama app, email, tautan
   privacy, lalu **Publish app** (selama "Testing", hanya penguji terdaftar yang bisa masuk).
4. Isi `GOOGLE_CLIENT_ID` yang sama di `backend/deploy/.env` (server) dan
   `mobile/apps/journal/env/prod.json`. Server dulu, baru build app. `./deploy.sh check`
   menampilkannya di baris Google.

Kalau memilih akun langsung kembali tanpa pesan apa pun, hampir selalu SHA-1 yang belum terdaftar:
Android melaporkannya sebagai "canceled". `adb logcat | grep "Google sign-in"` menunjukkannya.

Spec auth: `openapi/auth.yaml`, dan di dev bisa dibuka di http://localhost:8000/_allauth/openapi.html.
