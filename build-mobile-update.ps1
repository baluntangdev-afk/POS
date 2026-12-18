# build-mobile-update.ps1
# Builds the POS Mobile release APK and publishes it for the in-app updater.
#
# Phones read  https://pos-kiosk-updates-138798371201.s3.ap-southeast-1.amazonaws.com/mobile-pos/pos-mobile.json
# (lib/core/updates/update_config.dart) every time the app opens, and offer the
# update when its version_code is higher than the installed one.
#
# Files written to .\update-package-mobile\ and uploaded to s3://<bucket>/mobile-pos/ :
#   pos-mobile-<version>-<code>.apk
#   pos-mobile.json            <- uploaded last, so it never points at a missing APK
#
# The version comes from mobile\pubspec.yaml (version: 1.6.2+12). Raise the number after
# the "+" for every release; the app only updates when that number is higher.
#
# Every release must be signed with the same key or Android refuses to install it over
# the old one. Without mobile\android\key.properties the APK is signed with this PC's
# debug key, so keep building releases on this PC.
#
# Usage:
#   .\build-mobile-update.ps1                         # build + upload
#   .\build-mobile-update.ps1 -Notes "Split payment fixes"
#   .\build-mobile-update.ps1 -SkipBuild              # publish the APK already in mobile\build
#   .\build-mobile-update.ps1 -NoUpload               # build the package only

param(
    [string]$Notes = "",
    [string]$Bucket = "pos-kiosk-updates-138798371201",
    [string]$Prefix = "mobile-pos",
    [string]$Region = "ap-southeast-1",
    [string]$AwsProfile = "pos-jufiel",
    [switch]$SkipBuild,
    [switch]$NoUpload
)

$ErrorActionPreference = "Stop"
$MobileDir = Join-Path $PSScriptRoot "mobile"
$OutDir    = Join-Path $PSScriptRoot "update-package-mobile"
$ApkOut    = Join-Path $MobileDir "build\app\outputs\flutter-apk\app-release.apk"
$base      = "https://$Bucket.s3.$Region.amazonaws.com/$Prefix"

$line = Get-Content (Join-Path $MobileDir "pubspec.yaml") | Where-Object { $_ -match '^version:\s*' } | Select-Object -First 1
if ($line -notmatch 'version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)') {
    Write-Host "Could not read 'version: x.y.z+n' from mobile\pubspec.yaml" -ForegroundColor Red
    exit 1
}
$versionName = $Matches[1]
$versionCode = [int]$Matches[2]

if (-not (Test-Path (Join-Path $MobileDir "android\key.properties"))) {
    Write-Host "NOTE: mobile\android\key.properties not found; signing with this PC's debug key." -ForegroundColor Yellow
}

Write-Host "Version $versionName (version_code $versionCode)" -ForegroundColor Yellow

if (-not $NoUpload) {
    $published = $null
    try {
        $published = Invoke-RestMethod -Uri "$base/pos-mobile.json" -Headers @{ "Cache-Control" = "no-cache" } -TimeoutSec 20
    } catch {
        # Nothing published yet.
    }
    if ($published -and [int]$published.version_code -ge $versionCode) {
        Write-Host "S3 already has version_code $($published.version_code) ($($published.version_name)). Raise the +number in mobile\pubspec.yaml first." -ForegroundColor Red
        exit 1
    }
}

if (-not $SkipBuild) {
    Push-Location $MobileDir
    try {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
        dart run build_runner build
        if ($LASTEXITCODE -ne 0) { throw "build_runner failed" }
        flutter build apk --release
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed" }
    } finally {
        Pop-Location
    }
}

if (-not (Test-Path $ApkOut)) {
    Write-Host "No APK at $ApkOut. Run without -SkipBuild." -ForegroundColor Red
    exit 1
}

# Refuse to publish an APK built before the current version was set: with -SkipBuild a
# failed/forgotten build would otherwise ship the previous APK under the new version number.
$pubspecFile = Join-Path $MobileDir "pubspec.yaml"
if ((Get-Item $ApkOut).LastWriteTime -lt (Get-Item $pubspecFile).LastWriteTime) {
    Write-Host "The APK is older than pubspec.yaml - rebuild it before publishing (flutter build apk --release)." -ForegroundColor Red
    exit 1
}

New-Item -ItemType Directory -Force $OutDir | Out-Null
$apkName = "pos-mobile-$versionName-$versionCode.apk"
$apkPath = Join-Path $OutDir $apkName
Copy-Item $ApkOut $apkPath -Force

$manifest = [ordered]@{
    version_code = $versionCode
    version_name = $versionName
    apk_url      = "$base/$apkName"
    apk_sha256   = (Get-FileHash $apkPath -Algorithm SHA256).Hash.ToLower()
}
if ($Notes -ne "") { $manifest.notes = $Notes }
$jsonPath = Join-Path $OutDir "pos-mobile.json"
[System.IO.File]::WriteAllText($jsonPath, ($manifest | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))

Write-Host "`nUpdate package: $OutDir" -ForegroundColor Green
Get-ChildItem $OutDir | ForEach-Object { Write-Host ("  {0}  {1} MB" -f $_.Name, [math]::Round($_.Length / 1MB, 2)) }

if ($NoUpload) { exit 0 }

$s3 = "s3://$Bucket/$Prefix"
aws s3 cp $apkPath "$s3/$apkName" --profile $AwsProfile --region $Region `
    --content-type "application/vnd.android.package-archive"
if ($LASTEXITCODE -ne 0) { throw "APK upload failed" }

aws s3 cp $jsonPath "$s3/pos-mobile.json" --profile $AwsProfile --region $Region `
    --content-type "application/json" --cache-control "no-cache, max-age=0"
if ($LASTEXITCODE -ne 0) { throw "pos-mobile.json upload failed" }

$check = Invoke-RestMethod -Uri "$base/pos-mobile.json" -Headers @{ "Cache-Control" = "no-cache" } -TimeoutSec 20
Write-Host "`nPublished: $base/pos-mobile.json -> $($check.version_name) (code $($check.version_code))" -ForegroundColor Green
