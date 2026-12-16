# publish-update.ps1
# Uploads the update files to the POS update bucket (AWS account 138798371201).
# The apps read  https://<bucket>.s3.<region>.amazonaws.com/pos-kiosk.json
#
# Usage:
#   .\publish-update.ps1                 # Android: update-package\live\pos-kiosk.apk + pos-kiosk.json
#   .\publish-update.ps1 -WithWindows    # also upload the Windows installer named in the manifest
#
# Windows: the manifest must contain windows_url / windows_sha256 (build-update-package.ps1
# writes them). Upload the manifest LAST so devices never see a manifest pointing at a missing file.

param(
    [string]$Bucket = "pos-kiosk-updates-138798371201",
    [string]$Region = "ap-southeast-1",
    [string]$AwsProfile = "pos-jufiel",
    [string]$Dir = (Join-Path $PSScriptRoot "update-package\live"),
    [switch]$WithWindows
)

$ErrorActionPreference = "Stop"
$manifestPath = Join-Path $Dir "pos-kiosk.json"
if (-not (Test-Path $manifestPath)) { throw "Missing $manifestPath" }
$m = Get-Content $manifestPath -Raw | ConvertFrom-Json

function Send($file, $name, $type) {
    Write-Host "Uploading $name ..." -ForegroundColor Cyan
    aws s3 cp $file "s3://$Bucket/$name" --content-type $type --cache-control "no-cache" --profile $AwsProfile --region $Region
    if ($LASTEXITCODE -ne 0) { throw "upload of $name failed" }
}

$apk = Join-Path $Dir "pos-kiosk.apk"
if ($m.apk_url) {
    if (-not (Test-Path $apk)) { throw "Missing $apk" }
    if ((Get-FileHash $apk -Algorithm SHA256).Hash.ToLower() -ne $m.apk_sha256) { throw "APK does not match apk_sha256 in manifest" }
    Send $apk "pos-kiosk.apk" "application/vnd.android.package-archive"
}
if ($WithWindows) {
    if (-not $m.windows_url) { throw "Manifest has no windows_url" }
    $exeName = Split-Path $m.windows_url -Leaf
    $exe = Join-Path $Dir $exeName
    if (-not (Test-Path $exe)) { throw "Missing $exe" }
    if ((Get-FileHash $exe -Algorithm SHA256).Hash.ToLower() -ne $m.windows_sha256) { throw "Installer does not match windows_sha256" }
    Send $exe $exeName "application/octet-stream"
}
Send $manifestPath "pos-kiosk.json" "application/json"

Write-Host "`nPublished v$($m.version_name) (code $($m.version_code))" -ForegroundColor Green
Write-Host "Manifest: https://$Bucket.s3.$Region.amazonaws.com/pos-kiosk.json"
