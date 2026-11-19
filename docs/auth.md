# Auth

- **django-allauth headless**, client `app`, strategi **JWT** (RS256). Access token 5 menit,
  refresh token 30 hari dengan **rotasi**. Validasi stateless (tanpa query DB per request).
- Login hanya dengan email. Verifikasi email dan reset password memakai **kode**, jadi tidak perlu
  deep link.
- DRF memakai `JWTTokenAuthentication` milik allauth, sehingga satu token berlaku untuk semua endpoint.
- Flutter: `AuthInterceptor` (Dio `QueuedInterceptor`) menyisipkan bearer token dan melakukan
  refresh **sekali** walaupun banyak request kena 401 bersamaan. Kalau refresh ditolak, user
  di-logout. Kalau sedang offline, user **tidak** di-logout. Token disimpan di Keychain/Keystore.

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

Spec auth: `openapi/auth.yaml`, dan di dev bisa dibuka di http://localhost:8000/_allauth/openapi.html.
