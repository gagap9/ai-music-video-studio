# AI Music Video Studio — Foundation Starter

Fondasi tahap pertama untuk aplikasi AI Music Video Studio.

## Stack
- Mobile: Flutter
- Backend: FastAPI + SQLAlchemy
- Database: PostgreSQL
- Queue/cache: Redis
- Local development: Docker Compose

## Menjalankan backend
1. Salin `.env.example` menjadi `.env`.
2. Ganti `JWT_SECRET_KEY` dan password database.
3. Jalankan:

```powershell
docker compose up --build -d
docker compose logs -f api
```

4. Buka dokumentasi API: http://localhost:8000/docs
5. Health check: http://localhost:8000/api/v1/health

## Menjalankan Flutter
Pastikan Flutter SDK dan Android SDK sudah terpasang.

```powershell
cd mobile/flutter_app
flutter pub get
flutter run
```

Untuk Android Emulator, base URL default menggunakan `10.0.2.2:8000`.
Untuk perangkat fisik, ubah `ApiClient.baseUrl` di `lib/core/api_client.dart`
menjadi alamat IP komputer pengembang pada jaringan lokal.

## Endpoint awal
- `POST /api/v1/auth/register`
- `POST /api/v1/auth/login`
- `GET /api/v1/auth/me`
- `GET /api/v1/projects`
- `POST /api/v1/projects`
- `GET /api/v1/projects/{project_id}`
- `PATCH /api/v1/projects/{project_id}`
- `DELETE /api/v1/projects/{project_id}`
- `GET /api/v1/health`

## Catatan tahap pertama
Upload file foto dan MP3 belum diaktifkan pada starter ini. Tahap berikutnya adalah
menambahkan object storage S3-compatible, signed upload URL, tabel asset, dan
validasi media. Jangan menyimpan file media besar langsung di PostgreSQL.

## Keamanan
- Ganti semua secret pada `.env`.
- Gunakan HTTPS dan managed database saat deployment cloud.
- Tambahkan rate limiting, email verification, refresh-token rotation,
  audit log, dan kebijakan retensi sebelum rilis publik.


## AI video generation (local and free)

Video generation uses local ComfyUI with Wan 2.2 TI2V 5B. No paid video-generation API key is required. See [ComfyUI local setup](docs/comfyui-local-setup.md) for model downloads, Windows setup, and Docker connection instructions. The ComfyUI GPU machine must remain on while video jobs are running.


Final music-video rendering uses the local FFmpeg worker to assemble generated scenes and mux the original MP3. See [video generation docs](docs/video-generation.md).
