# build-update-package.ps1
# Builds the Android APK for the current installer.iss version and writes the files
# the in-app updater downloads (Android + Windows) into .\update-package\:
#
#   pos-kiosk.json                    <- the manifest; host this at UPDATE_MANIFEST_URL
#   POSKiosk-<version>.apk
#   POSKiosk-Setup-<version>.exe      <- copied from be\installer\output (run build-installer.ps1 first)
#
# Upload the whole folder to the host behind UPDATE_MANIFEST_URL.
#
# Usage:
#   .\build-update-package.ps1 -BaseUrl https://updates.example.com/pos
#   .\build-update-package.ps1 -BaseUrl https://updates.example.com/pos -Notes "Split payment, save ticket"
#   .\build-update-package.ps1 -BaseUrl ... -SkipApk     # Windows-only release

param(
    [Parameter(Mandatory = $true)][string]$BaseUrl,
    [string]$Notes = "",
    [switch]$SkipApk
)

$ErrorActionPreference = "Stop"
$ProjectRoot = $PSScriptRoot
$KioskDir    = "$ProjectRoot\kiosk"
$IssPath     = "$ProjectRoot\be\installer\installer.iss"
$InstallerOut = "$ProjectRoot\be\installer\output"
$OutDir      = "$ProjectRoot\update-package"

$version = (Get-Content $IssPath | Select-String '#define MyAppVersion').ToString() -replace '.*"([^"]+)".*','$1'
$p = $version.Split('.')
$code = [int]$p[0] * 10000 + [int]$p[1] * 100 + [int]$p[2]
$base = $BaseUrl.TrimEnd('/')

Write-Host "Version $version (version_code $code)" -ForegroundColor Yellow
New-Item -ItemType Directory -Force $OutDir | Out-Null

$manifest = [ordered]@{
    version_code = $code
    version_name = $version
}
if ($Notes -ne "") { $manifest.notes = $Notes }

if (-not $SkipApk) {
    Write-Host "`n==> Building Android APK..." -ForegroundColor Cyan
    Push-Location $KioskDir
    flutter pub get
    dart run build_runner build --delete-conflicting-outputs
    flutter build apk --release --build-name $version --build-number $code
    if ($LASTEXITCODE -ne 0) { Pop-Location; Write-Host "APK build failed." -ForegroundColor Red; exit 1 }
    Pop-Location
    $apkName = "POSKiosk-$version.apk"
    Copy-Item "$KioskDir\build\app\outputs\flutter-apk\app-release.apk" "$OutDir\$apkName" -Force
    $manifest.apk_url    = "$base/$apkName"
    $manifest.apk_sha256 = (Get-FileHash "$OutDir\$apkName" -Algorithm SHA256).Hash.ToLower()
}

$setupName = "POSKiosk-Setup-$version.exe"
$setupSrc  = "$InstallerOut\$setupName"
if (Test-Path $setupSrc) {
    Copy-Item $setupSrc "$OutDir\$setupName" -Force
    $manifest.windows_url    = "$base/$setupName"
    $manifest.windows_sha256 = (Get-FileHash "$OutDir\$setupName" -Algorithm SHA256).Hash.ToLower()
} else {
    Write-Host "WARNING: $setupSrc not found - run build-installer.ps1 first. Windows terminals will not be offered this update." -ForegroundColor Yellow
}

$json = $manifest | ConvertTo-Json
[System.IO.File]::WriteAllText("$OutDir\pos-kiosk.json", $json, (New-Object System.Text.UTF8Encoding($false)))

Write-Host "`nUpdate package ready: $OutDir" -ForegroundColor Green
Get-ChildItem $OutDir | ForEach-Object { Write-Host ("  {0}  {1} MB" -f $_.Name, [math]::Round($_.Length/1MB,2)) }
Write-Host "`nUpload this folder so that $base/pos-kiosk.json is reachable, and build the apps with UPDATE_MANIFEST_URL=$base/pos-kiosk.json"
