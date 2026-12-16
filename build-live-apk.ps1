# build-live-apk.ps1
# Builds the LIVE Android APK that checks the S3 update bucket, and writes
#   update-package\live\pos-kiosk.apk
#   update-package\live\pos-kiosk.json
#
# Usage:  .\build-live-apk.ps1                (version taken from installer.iss)
#         .\build-live-apk.ps1 -Notes "..."   (release notes shown in the update dialog)
#
# envied bakes .env values into env.g.dart at code-gen time, and build_runner caches by
# input hash, so a temporary tag line is added to env.dart to force regeneration and
# removed afterwards (the original .env and generated file are restored at the end).

param(
    [string]$Bucket = "pos-kiosk-updates-138798371201",
    [string]$Region = "ap-southeast-1",
    [string]$Notes = "",
    # Default POS backend address built into the APK (can still be changed on the device).
    [string]$BackendUrl = "http://192.168.1.8:3100"
)

$ErrorActionPreference = "Stop"
$root   = $PSScriptRoot
$kiosk  = Join-Path $root "kiosk"
$iss    = Join-Path $root "be\installer\installer.iss"
$outDir = Join-Path $root "update-package\live"
$envFile = Join-Path $kiosk ".env"
$envBak  = Join-Path $kiosk ".env.livebuild.bak"
$envDart = Join-Path $kiosk "lib\config\environment\env.dart"

$base = "https://$Bucket.s3.$Region.amazonaws.com"
$manifestUrl = "$base/pos-kiosk.json"

$version = (Get-Content $iss | Select-String '#define MyAppVersion').ToString() -replace '.*"([^"]+)".*','$1'
$p = $version.Split('.')
$code = [int]$p[0] * 10000 + [int]$p[1] * 100 + [int]$p[2]
Write-Host "Live APK $version (code $code), manifest $manifestUrl" -ForegroundColor Yellow

$origEnvLines = [System.IO.File]::ReadAllLines($envFile)
$origDart = [System.IO.File]::ReadAllText($envDart)
Copy-Item $envFile $envBak -Force

try {
    $lines = @($origEnvLines | Where-Object { $_ -notmatch '^\s*(UPDATE_MANIFEST_URL|BACKEND_API_BASE_URL)=' })
    $lines += "UPDATE_MANIFEST_URL=$manifestUrl"
    $lines += "BACKEND_API_BASE_URL=$BackendUrl"
    [System.IO.File]::WriteAllLines($envFile, $lines)
    [System.IO.File]::WriteAllText($envDart, $origDart + "`n// apk-build-tag $(Get-Date -Format o)`n")

    Push-Location $kiosk
    try {
        cmd /c "flutter pub get 2>&1"
        cmd /c "dart run build_runner build --delete-conflicting-outputs 2>&1"
        cmd /c "flutter build apk --release --build-name $version --build-number $code 2>&1"
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed" }
    } finally { Pop-Location }

    New-Item -ItemType Directory -Force $outDir | Out-Null
    $apk = Join-Path $outDir "pos-kiosk.apk"
    Copy-Item (Join-Path $kiosk "build\app\outputs\flutter-apk\app-release.apk") $apk -Force

    $manifest = [ordered]@{
        version_code = $code
        version_name = $version
        apk_url      = "$base/pos-kiosk.apk"
        apk_sha256   = (Get-FileHash $apk -Algorithm SHA256).Hash.ToLower()
    }
    if ($Notes -ne "") { $manifest.notes = $Notes }
    [System.IO.File]::WriteAllText((Join-Path $outDir "pos-kiosk.json"),
        ($manifest | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Built $apk" -ForegroundColor Green
}
finally {
    [System.IO.File]::WriteAllText($envDart, $origDart)
    Copy-Item $envBak $envFile -Force
    Remove-Item $envBak -Force -ErrorAction SilentlyContinue
    Push-Location $kiosk
    try { cmd /c "dart run build_runner build --delete-conflicting-outputs 2>&1" | Out-Null } finally { Pop-Location }
}
