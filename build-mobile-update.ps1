# build-mobile-update.ps1
# Builds the POS Mobile release APK and writes the files the in-app updater reads
# into .\update-package-mobile\ :
#
#   pos-mobile.json            <- version file; the app reads this file
#   pos-mobile-<version>.apk
#
# Upload both files to the folder the app reads from. By default that is
#   https://pos-kiosk-updates-138798371201.s3.ap-southeast-1.amazonaws.com/mobile-pos/
# (override per build with  flutter build apk --dart-define=UPDATE_MANIFEST_URL=<full json url>).
# Phones then offer the update every time the app opens (or Settings > App Updates).
#
# The version comes from mobile\pubspec.yaml (version: 1.2.0+3). Raise the number after
# the "+" for every release, the app only updates when that number is higher.
#
# Every release must be signed with the same key or Android refuses to install it over
# the old one. Create mobile\android\key.properties (see app\build.gradle.kts) first.
#
# Usage:
#   .\build-mobile-update.ps1 -BaseUrl https://pos-kiosk-updates-138798371201.s3.ap-southeast-1.amazonaws.com/mobile-pos
#   .\build-mobile-update.ps1 -BaseUrl https://pos-kiosk-updates-138798371201.s3.ap-southeast-1.amazonaws.com/mobile-pos -Notes "Split payment, saved tickets, cash fund"

param(
    [Parameter(Mandatory = $true)][string]$BaseUrl,
    [string]$Notes = ""
)

$ErrorActionPreference = "Stop"
$MobileDir = Join-Path $PSScriptRoot "mobile"
$OutDir    = Join-Path $PSScriptRoot "update-package-mobile"

$line = Get-Content (Join-Path $MobileDir "pubspec.yaml") | Where-Object { $_ -match '^version:\s*' } | Select-Object -First 1
if ($line -notmatch 'version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)') {
    Write-Host "Could not read 'version: x.y.z+n' from mobile\pubspec.yaml" -ForegroundColor Red
    exit 1
}
$versionName = $Matches[1]
$versionCode = [int]$Matches[2]
$base = $BaseUrl.TrimEnd('/')

if (-not (Test-Path (Join-Path $MobileDir "android\key.properties"))) {
    Write-Host "WARNING: mobile\android\key.properties not found. The APK will be signed with this PC's debug key; phones will only accept updates built on the same PC." -ForegroundColor Yellow
}

Write-Host "Version $versionName (version_code $versionCode)" -ForegroundColor Yellow
New-Item -ItemType Directory -Force $OutDir | Out-Null

Push-Location $MobileDir
try {
    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
    dart run build_runner build --delete-conflicting-outputs
    if ($LASTEXITCODE -ne 0) { throw "build_runner failed" }
    flutter build apk --release
    if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed" }
} finally {
    Pop-Location
}

$apkName = "pos-mobile-$versionName.apk"
Copy-Item (Join-Path $MobileDir "build\app\outputs\flutter-apk\app-release.apk") (Join-Path $OutDir $apkName) -Force

$manifest = [ordered]@{
    version_code = $versionCode
    version_name = $versionName
    apk_url      = "$base/$apkName"
    apk_sha256   = (Get-FileHash (Join-Path $OutDir $apkName) -Algorithm SHA256).Hash.ToLower()
}
if ($Notes -ne "") { $manifest.notes = $Notes }

$json = $manifest | ConvertTo-Json
[System.IO.File]::WriteAllText((Join-Path $OutDir "pos-mobile.json"), $json, (New-Object System.Text.UTF8Encoding($false)))

Write-Host "`nUpdate package ready: $OutDir" -ForegroundColor Green
Get-ChildItem $OutDir | ForEach-Object { Write-Host ("  {0}  {1} MB" -f $_.Name, [math]::Round($_.Length / 1MB, 2)) }
Write-Host "`nUpload both files so that $base/pos-mobile.json is reachable."
