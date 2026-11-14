# Tahap 2 — Autentikasi dan Manajemen Konten

## Perubahan pada branch ini

- API client Flutter dengan deteksi host GitHub Codespaces dan dukungan API_BASE_URL.
- Token bearer dilampirkan otomatis pada permintaan API.
- Penyimpanan access token menggunakan flutter_secure_storage.
- Registrasi, login, pemulihan sesi, profil pengguna, dan logout.
- Proteksi navigasi dashboard dan halaman proyek dengan GoRouter.
- Dashboard menampilkan status backend dan daftar proyek dari API.
- Membuat serta menghapus proyek melalui FastAPI.
- Membuat band dan menambahkan karakter beserta instrumennya.
- Widget test dan test resolusi alamat API.
- GitHub Actions untuk flutter analyze dan flutter test.

## Kontrak backend yang digunakan

- POST /api/v1/auth/register — JSON email dan password, respons UserOut.
- POST /api/v1/auth/login — JSON email dan password, respons TokenOut.
- GET /api/v1/auth/me — profil pengguna dengan bearer token.
- GET|POST /api/v1/projects — daftar dan membuat proyek.
- DELETE /api/v1/projects/{project_id} — menghapus proyek milik pengguna.
- GET|POST /api/v1/bands — daftar dan membuat band.
- GET|POST /api/v1/bands/{band_id}/characters — daftar dan menambah karakter.

## Batasan yang masih tersisa

- Backend saat ini menggunakan access token 60 menit; refresh-token rotation belum tersedia.
- Verifikasi email dan pemulihan password belum tersedia.
- Upload gambar karakter dan MP3 belum tersedia.
- Analisis musik AI, adapter provider video, worker rendering, dan ekspor video akan menjadi tahapan berikutnya.
- Perubahan pada branch ini belum dianggap terverifikasi sampai workflow Flutter CI dan uji runtime Codespaces berhasil.
