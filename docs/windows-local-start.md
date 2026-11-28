# Menjalankan AI Music Video Studio secara lokal (Windows)

## Prasyarat

- Docker Desktop aktif.
- ComfyUI Windows Portable serta model Wan 2.2 TI2V 5B sudah dipasang.
- Flutter SDK tersedia jika UI Web ingin dijalankan langsung di Windows.
- Sediakan sekitar 18 GB untuk model Wan dan ruang tambahan untuk hasil serta file sementara.

## Langkah cepat

Dari folder utama repository:

~~~powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\start_local_studio.ps1 -ComfyUIRoot "D:\ComfyUI_windows_portable\ComfyUI" -LaunchFlutter
~~~

Ganti path sesuai lokasi ComfyUI Anda. Skrip memeriksa model, menyalakan ComfyUI, membangun Docker API/worker, menunggu API sehat, dan memverifikasi koneksi ComfyUI dari container API serta worker. Jika Flutter SDK terpasang, skrip juga menjalankan Flutter Web.

Jika ComfyUI sudah berjalan pada port 8188:

~~~powershell
.\scripts\start_local_studio.ps1 -LaunchFlutter
~~~

## Pertama kali

Jika file .env belum ada, skrip menyalin .env.example menjadi .env lalu berhenti. Isi DB_PASSWORD dan JWT_SECRET_KEY, kemudian jalankan ulang. Jangan commit file .env atau secret ke GitHub.

Unduh model Wan dengan:

~~~powershell
.\scripts\setup_comfyui_wan22.ps1 -ComfyUIRoot "D:\ComfyUI_windows_portable\ComfyUI"
~~~

## Keamanan dan batas jaringan

- ComfyUI perlu listen pada port 8188 agar container Docker lokal dapat mengaksesnya. Jangan membuka port ini ke internet atau jaringan publik.
- COMFYUI_URL default Docker Desktop adalah http://host.docker.internal:8188.
- Jangan gunakan Codespaces sebagai backend/worker untuk generasi gratis di laptop terpisah. host.docker.internal dari Codespaces tidak menunjuk ke laptop Windows.
- Komputer harus tetap menyala selama generasi Wan dan rendering FFmpeg.
- Generasi Wan memakai GPU; rendering final menggunakan CPU melalui FFmpeg.

## Menghentikan layanan Docker

~~~powershell
docker compose stop
~~~

Perintah tersebut menghentikan API, worker, PostgreSQL, dan Redis. ComfyUI yang dijalankan terpisah dihentikan pada jendelanya sendiri.
