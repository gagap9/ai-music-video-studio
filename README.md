# AI Music Video Studio

Aplikasi Flutter + FastAPI untuk membuat video musik dari MP3 dan karakter band menggunakan generasi video lokal.

## Teknologi

- **Mobile/Web:** Flutter
- **Backend:** FastAPI, SQLAlchemy, PostgreSQL
- **Queue:** Celery + Redis
- **AI video:** ComfyUI + Wan 2.2 TI2V 5B (GPU lokal)
- **Final rendering:** FFmpeg (CPU lokal)
- **Storage:** local development atau S3-compatible object storage

## Fitur yang tersedia di source code

1. Akun pengguna dan autentikasi.
2. Manajemen proyek, band, dan karakter.
3. Upload foto karakter serta MP3.
4. Analisis musik: durasi, perkiraan BPM, beat, dan nada dasar.
5. Pembuatan klip sekitar lima detik per scene melalui ComfyUI Wan 2.2 TI2V 5B.
6. Pemantauan status scene dan pengulangan scene yang gagal.
7. Perakitan scene menjadi MP4 final, pemotongan sesuai timeline lagu, dan penggabungan MP3 asli melalui FFmpeg.
8. Pratinjau MP4 final dengan tautan pemutaran singkat yang terautentikasi.

Generasi video menggunakan GPU komputer sendiri, bukan API berbayar. Komputer harus tetap menyala selama generasi Wan dan rendering akhir. Model TI2V menggunakan gambar referensi dan prompt, bukan audio-driven motion; sinkronisasi gerakan instrumen dan lip-sync tidak dijamin.

## Menjalankan secara lokal di Windows

Baca panduan lengkap: [Windows local startup](docs/windows-local-start.md).

Setelah Docker Desktop, ComfyUI Portable, dan model Wan dipasang, jalankan dari folder repository:

~~~powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\start_local_studio.ps1 -ComfyUIRoot "D:\ComfyUI_windows_portable\ComfyUI" -LaunchFlutter
~~~

Ganti lokasi folder ComfyUI dengan lokasi instalasi Anda. Skrip akan memeriksa model, menyalakan ComfyUI, membangun backend/worker, memeriksa koneksi antarlayanan, lalu menjalankan Flutter Web jika Flutter SDK tersedia.

Untuk mengunduh model Wan, gunakan:

~~~powershell
.\scripts\setup_comfyui_wan22.ps1 -ComfyUIRoot "D:\ComfyUI_windows_portable\ComfyUI"
~~~

Jika file .env belum ada, salin .env.example, isi DB_PASSWORD dan JWT_SECRET_KEY, lalu jalankan startup script kembali. Jangan commit file .env atau secret.

## Endpoint penting

- GET /api/v1/health
- GET /api/v1/video-provider/status
- POST /api/v1/projects/{project_id}/video-generations
- GET /api/v1/video-generations/{generation_id}
- GET /api/v1/video-generations/{generation_id}/scenes
- POST /api/v1/video-generations/{generation_id}/renders
- GET /api/v1/video-generations/{generation_id}/renders
- GET /api/v1/video-renders/{render_id}

Dokumentasi API tersedia di http://localhost:8000/docs setelah backend berjalan.

## Catatan penting

- Model Wan 2.2 TI2V 5B berukuran besar (sekitar 16.9 GB total untuk diffusion, text encoder, dan VAE); siapkan ruang SSD tambahan untuk cache dan output.
- Profil awal mendukung 16:9 dan 9:16 pada resolusi 720p-class.
- Jangan membuka port ComfyUI 8188 ke internet publik.
- Codespaces dapat digunakan untuk pengembangan kode, tetapi ComfyUI lokal di laptop tidak dapat dijangkau oleh worker Codespaces melalui host.docker.internal. Untuk generasi gratis, jalankan API dan worker pada komputer yang sama dengan ComfyUI atau gunakan jaringan privat yang aman.
