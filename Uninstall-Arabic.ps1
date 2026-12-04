param(
    [string]$BambuDir = ""
)

$ErrorActionPreference = "Stop"

$TargetDir = if ($BambuDir) { $BambuDir } else { "C:\Program Files\Bambu Studio" }
if (-not (Test-Path (Join-Path $TargetDir "bambu-studio.exe"))) {
    Write-Error "Bambu Studio not found at '$TargetDir'. Pass -BambuDir."
    exit 1
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
$needsAdmin = $false
if (-not $isAdmin) {
    $probe = Join-Path $TargetDir (".ar_uninst_probe_" + [guid]::NewGuid().ToString("N"))
    try {
        [System.IO.File]::WriteAllText($probe, "")
        Remove-Item -Force -ErrorAction SilentlyContinue $probe
    } catch {
        $needsAdmin = $true
    }
}
if ($needsAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -BambuDir `"$TargetDir`"" -Wait
    exit $LASTEXITCODE
}

if (Get-Process -Name "bambu-studio" -ErrorAction SilentlyContinue) {
    Write-Error "Please close Bambu Studio before uninstalling."
    exit 1
}

Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "version.dll")
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "dbgeng.dll")
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "bambu_arabic.ini")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "resources\i18n\ar")
$trMoBak = Join-Path $TargetDir "resources\i18n\tr\BambuStudio.mo.pre_arabic_bak"
if (Test-Path $trMoBak) { Move-Item -Force $trMoBak (Join-Path $TargetDir "resources\i18n\tr\BambuStudio.mo") }
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "resources\fonts\NotoSansArabic-Regular.ttf")
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "resources\fonts\NotoSansArabic-Bold.ttf")

foreach ($rel in @("web\data\text.js", "web\device_page_html\js\i18n.js")) {
    $p = Join-Path $TargetDir "resources\$rel"
    $bak = "$p.bak"
    if (Test-Path $bak) {
        Move-Item -Force $bak $p
    }
}

$DevLocales = Join-Path $TargetDir "resources\web\device_page_html\locales"
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $DevLocales "ar.js"), (Join-Path $DevLocales "ar_SA.js")
$trDevBak = Join-Path $DevLocales "tr_TR.js.pre_arabic_bak"
if (Test-Path $trDevBak) { Move-Item -Force $trDevBak (Join-Path $DevLocales "tr_TR.js") }

$HmsDir = Join-Path $TargetDir "resources\hms"
if (Test-Path $HmsDir) {
    Get-ChildItem $HmsDir -Filter "hms_ar_*.json" | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem $HmsDir -Filter "hms_tr_*.json" | Remove-Item -Force -ErrorAction SilentlyContinue
}

$ConfPath = Join-Path $env:APPDATA "BambuStudio\BambuStudio.conf"
if (Test-Path $ConfPath) {
    $confRaw = Get-Content -Raw -Encoding UTF8 $ConfPath
    if ($confRaw -match '"language"\s*:\s*"(ar|tr|tr_TR)"') {
        $confNew = [regex]::Replace($confRaw, '"language"\s*:\s*"(ar|tr|tr_TR)"', '"language": "en_GB"', 1)
        [System.IO.File]::WriteAllText($ConfPath, $confNew, [System.Text.UTF8Encoding]::new($false))
    }
}

Write-Host "BambuStudio-Arabic uninstalled cleanly." -ForegroundColor Green
