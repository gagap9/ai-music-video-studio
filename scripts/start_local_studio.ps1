param(
    [string]$ComfyUIRoot,
    [switch]$LaunchFlutter
)
$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Push-Location $repoRoot
try {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw "Docker CLI tidak ditemukan. Jalankan Docker Desktop terlebih dahulu."
    }
    docker compose version
    if ($LASTEXITCODE -ne 0) { throw "Docker Compose tidak tersedia." }

    if (-not (Test-Path ".env")) {
        Copy-Item ".env.example" ".env"
        throw "File .env dibuat. Isi DB_PASSWORD dan JWT_SECRET_KEY, lalu jalankan ulang."
    }

    $comfyUrl = "http://127.0.0.1:8188"
    $comfyReady = $false
    try {
        $null = Invoke-RestMethod -Uri "$comfyUrl/system_stats" -TimeoutSec 4
        $comfyReady = $true
    } catch { $comfyReady = $false }

    if (-not $comfyReady) {
        if ([string]::IsNullOrWhiteSpace($ComfyUIRoot)) {
            throw "ComfyUI belum aktif. Berikan -ComfyUIRoot 'D:\ComfyUI_windows_portable\ComfyUI'."
        }
        if (-not (Test-Path -LiteralPath $ComfyUIRoot -PathType Container)) {
            throw "Folder ComfyUI tidak ditemukan: $ComfyUIRoot"
        }

        $root = (Resolve-Path -LiteralPath $ComfyUIRoot).Path
        $models = @(
            (Join-Path $root "models\diffusion_models\wan2.2_ti2v_5B_fp16.safetensors"),
            (Join-Path $root "models\text_encoders\umt5_xxl_fp8_e4m3fn_scaled.safetensors"),
            (Join-Path $root "models\vae\wan2.2_vae.safetensors")
        )
        $missing = @($models | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) })
        if ($missing.Count -gt 0) {
            Write-Host "Model Wan belum lengkap:" -ForegroundColor Yellow
            $missing | ForEach-Object { Write-Host " - $_" }
            Write-Host ('.\scripts\setup_comfyui_wan22.ps1 -ComfyUIRoot "' + $root + '"')
            throw "Lengkapi model Wan sebelum melanjutkan."
        }

        $portableRoot = Split-Path -Parent $root
        $pythonExe = Join-Path $portableRoot "python_embeded\python.exe"
        $mainPy = Join-Path $root "main.py"
        if (-not (Test-Path -LiteralPath $pythonExe -PathType Leaf)) {
            throw "Embedded Python tidak ditemukan: $pythonExe"
        }
        if (-not (Test-Path -LiteralPath $mainPy -PathType Leaf)) {
            throw "main.py tidak ditemukan: $mainPy"
        }

        $arguments = '-s "' + $mainPy + '" --windows-standalone-build --listen 0.0.0.0 --port 8188'
        Write-Host "Menyalakan ComfyUI Wan 2.2..." -ForegroundColor Yellow
        Start-Process -FilePath $pythonExe -ArgumentList $arguments -WorkingDirectory $portableRoot | Out-Null

        for ($attempt = 0; $attempt -lt 90; $attempt++) {
            Start-Sleep -Seconds 2
            try {
                $null = Invoke-RestMethod -Uri "$comfyUrl/system_stats" -TimeoutSec 4
                $comfyReady = $true
                break
            } catch { $comfyReady = $false }
        }
        if (-not $comfyReady) { throw "ComfyUI belum merespons pada port 8188." }
    }

    Write-Host "Membangun API, PostgreSQL, Redis, dan worker..." -ForegroundColor Yellow
    docker compose up --build -d
    if ($LASTEXITCODE -ne 0) { throw "Docker Compose gagal. Periksa docker compose logs api worker." }

    $apiReady = $false
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        Start-Sleep -Seconds 2
        try {
            $health = Invoke-RestMethod -Uri "http://127.0.0.1:8000/api/v1/health" -TimeoutSec 4
            if ($health.status -eq "ok" -and $health.database -eq "connected") {
                $apiReady = $true
                break
            }
        } catch { $apiReady = $false }
    }
    if (-not $apiReady) { throw "API belum sehat. Lihat docker compose logs api." }

    $pythonCheck = "import urllib.request; from app.core.config import settings; print(urllib.request.urlopen(settings.comfyui_url.rstrip('/') + '/system_stats', timeout=8).status)"
    $apiComfyConnected = $false
    for ($attempt = 0; $attempt -lt 15; $attempt++) {
        $apiCheck = docker compose exec -T api python -c $pythonCheck 2>&1
        if ($LASTEXITCODE -eq 0) {
            $apiComfyConnected = $true
            break
        }
        Start-Sleep -Seconds 2
    }
    if (-not $apiComfyConnected) {
        Write-Host ($apiCheck | Out-String)
        throw "Container API tidak dapat menjangkau ComfyUI. Periksa COMFYUI_URL dan firewall."
    }

    $workerComfyConnected = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        $workerCheck = docker compose exec -T worker python -c $pythonCheck 2>&1
        if ($LASTEXITCODE -eq 0) {
            $workerComfyConnected = $true
            break
        }
        Start-Sleep -Seconds 2
    }
    if (-not $workerComfyConnected) {
        Write-Host ($workerCheck | Out-String)
        throw "Worker belum siap atau tidak dapat menjangkau ComfyUI. Periksa docker compose logs worker, COMFYUI_URL, dan firewall."
    }

    Write-Host ""
    Write-Host "Backend dan ComfyUI siap:" -ForegroundColor Green
    Write-Host "API:      http://localhost:8000"
    Write-Host "API docs: http://localhost:8000/docs"
    Write-Host "ComfyUI:  http://localhost:8188"

    if ($LaunchFlutter) {
        if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
            Write-Warning "Flutter SDK tidak ditemukan di PATH."
        } else {
            $flutterDir = Join-Path $repoRoot "mobile\flutter_app"
            Push-Location $flutterDir
            try {
                flutter pub get
                if ($LASTEXITCODE -ne 0) { throw "flutter pub get gagal." }
            } finally { Pop-Location }

            $escapedPath = $flutterDir.Replace("'", "''")
            $command = "Set-Location -LiteralPath '$escapedPath'; flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5173"
            Start-Process powershell.exe -ArgumentList @("-NoExit", "-ExecutionPolicy", "Bypass", "-Command", $command) | Out-Null

            $flutterReady = $false
            for ($attempt = 0; $attempt -lt 60; $attempt++) {
                Start-Sleep -Seconds 2
                try {
                    $null = Invoke-WebRequest -Uri "http://127.0.0.1:5173" -TimeoutSec 3
                    $flutterReady = $true
                    break
                } catch { $flutterReady = $false }
            }
            if ($flutterReady) {
                Start-Process "http://localhost:5173"
            } else {
                Write-Warning "Flutter Web belum merespons. Periksa jendela Flutter untuk melihat error."
            }
        }
    } elseif (Get-Command flutter -ErrorAction SilentlyContinue) {
        Write-Host ""
        Write-Host "UI Flutter: cd mobile/flutter_app; flutter pub get; flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5173"
    } else {
        Write-Warning "Flutter SDK lokal belum tersedia. Backend dan ComfyUI sudah berjalan."
    }

    Write-Host "Biarkan komputer menyala selama generasi Wan dan rendering berlangsung." -ForegroundColor Yellow
} finally {
    Pop-Location
}
