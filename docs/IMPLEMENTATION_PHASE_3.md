# Tahap 3 — Media Assets dan Analisis Musik

## Yang ditambahkan

- Upload track MP3 ke proyek yang dimiliki pengguna.
- Upload foto referensi JPG, JPEG, PNG, dan WEBP ke karakter milik pengguna.
- Validasi ekstensi, MIME type, ukuran, serta signature file pada server.
- Penyimpanan lokal untuk pengembangan dan adapter S3-compatible untuk deployment.
- Endpoint daftar, unduh, dan hapus asset dengan pemeriksaan kepemilikan pengguna.
- Worker Celery/Redis untuk analisis audio di luar request API.
- Analisis durasi, BPM/tempo, posisi beat, estimasi key, RMS, dan spectral centroid.
- Halaman detail proyek Flutter untuk unggah MP3 dan melihat hasil analisis.
- Tombol upload foto referensi pada setiap karakter.
- GitHub Actions untuk compile dan unit test backend.

## API

- POST /api/v1/assets/upload — multipart file, purpose, dan project_id atau character_id.
- GET /api/v1/assets?project_id=... — daftar asset proyek.
- GET /api/v1/assets?character_id=... — daftar asset karakter.
- GET /api/v1/assets/{asset_id}/download — unduh file dengan otorisasi.
- DELETE /api/v1/assets/{asset_id} — hapus asset.
- POST /api/v1/projects/{project_id}/music-analyses — antrekan analisis track.
- GET /api/v1/projects/{project_id}/music-analyses — daftar analisis proyek.
- GET /api/v1/music-analyses/{analysis_id} — status/detail analisis.

## Infrastruktur lokal

Docker Compose menambahkan service `worker` dan volume bersama `media_data` untuk API dan worker.

Konfigurasi default menyimpan media pada volume lokal. Untuk produksi, set `STORAGE_BACKEND=s3` dan isi konfigurasi S3-compatible pada environment. Jangan commit secret.

## Batasan yang masih ada

- Analisis audio saat ini mengukur fitur dasar audio; belum memetakan section lagu (intro, verse, chorus, bridge) secara semantik.
- BPM dan key adalah estimasi algoritmik dan dapat keliru untuk musik dengan tempo berubah atau tonalitas ambigu.
- Belum ada sinkronisasi video, generasi shot, image-to-video provider, atau rendering final.
- Belum ada object-storage lifecycle policy, antivirus, thumbnail worker, atau migrasi Alembic.
- Untuk tabel baru di development, `create_all` akan membuat tabel yang belum ada. Produksi harus memakai migrasi database eksplisit.
