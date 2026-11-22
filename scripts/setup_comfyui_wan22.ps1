param(
    [Parameter(Mandatory = $true)]
    [string]$ComfyUIRoot
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $ComfyUIRoot -PathType Container)) {
    throw "Folder ComfyUI tidak ditemukan: $ComfyUIRoot"
}

$root = (Resolve-Path -LiteralPath $ComfyUIRoot).Path
$models = @(
    @{
        Name = "Wan 2.2 TI2V 5B diffusion model"
        Directory = "diffusion_models"
        File = "wan2.2_ti2v_5B_fp16.safetensors"
        Url = "https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/diffusion_models/wan2.2_ti2v_5B_fp16.safetensors"
        MinimumBytes = 8000000000
        EstimatedBytes = 9310000000
    },
    @{
        Name = "Wan UMT5 text encoder"
        Directory = "text_encoders"
        File = "umt5_xxl_fp8_e4m3fn_scaled.safetensors"
        Url = "https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors"
        MinimumBytes = 5000000000
        EstimatedBytes = 6270000000
    },
    @{
        Name = "Wan 2.2 VAE"
        Directory = "vae"
        File = "wan2.2_vae.safetensors"
        Url = "https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/vae/wan2.2_vae.safetensors"
        MinimumBytes = 1000000000
        EstimatedBytes = 1310000000
    }
)

$missingBytes = 0
foreach ($model in $models) {
    $targetDirectory = Join-Path (Join-Path $root "models") $model.Directory
    $target = Join-Path $targetDirectory $model.File
    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
        $missingBytes += [long]$model.EstimatedBytes
    }
}

$driveLetter = (Split-Path -Qualifier $root).TrimEnd([char[]]@(":", "\\"))
$drive = Get-PSDrive -Name $driveLetter
$requiredBytes = $missingBytes + 1GB
if ($drive.Free -lt $requiredBytes) {
    $requiredGb = [math]::Ceiling($requiredBytes / 1GB)
    $availableGb = [math]::Floor($drive.Free / 1GB)
    throw "Ruang kosong tidak cukup. Dibutuhkan sekitar $requiredGb GB, tersedia $availableGb GB pada drive $driveLetter."
}

if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
    throw "curl.exe tidak ditemukan. Windows 10/11 biasanya sudah menyertakannya."
}

foreach ($model in $models) {
    $targetDirectory = Join-Path (Join-Path $root "models") $model.Directory
    New-Item -ItemType Directory -Force -Path $targetDirectory | Out-Null

    $target = Join-Path $targetDirectory $model.File
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        $existing = (Get-Item -LiteralPath $target).Length
        if ($existing -ge $model.MinimumBytes) {
            Write-Host "Sudah tersedia: $($model.File)"
            continue
        }
        Remove-Item -LiteralPath $target -Force
    }

    $partial = "$target.download"
    Write-Host ""
    Write-Host "Mengunduh $($model.Name)"
    Write-Host "Tujuan: $target"
    Write-Host "Unduhan dapat dilanjutkan jika koneksi terputus."

    & curl.exe --location --fail --retry 5 --retry-delay 3 --continue-at - --output $partial $model.Url
    if ($LASTEXITCODE -ne 0) {
        throw "Unduhan gagal untuk $($model.File). Jalankan ulang skrip untuk melanjutkan."
    }

    $downloaded = (Get-Item -LiteralPath $partial).Length
    if ($downloaded -lt $model.MinimumBytes) {
        throw "Ukuran file $($model.File) tidak sesuai. File sementara dibiarkan agar unduhan dapat dilanjutkan."
    }

    Move-Item -LiteralPath $partial -Destination $target -Force
    Write-Host "Selesai: $($model.File)"
}

Write-Host ""
Write-Host "Semua model Wan 2.2 TI2V 5B sudah berada di folder ComfyUI."
Write-Host "Restart ComfyUI sebelum mengirim pekerjaan dari aplikasi."
