param(
    [string]$BambuDir = "",
    [switch]$Silent
)

$ErrorActionPreference = "Stop"

function Find-BambuDir {
    param([string]$Hint)
    if ($Hint -and (Test-Path (Join-Path $Hint "bambu-studio.exe"))) { return $Hint }
    $candidates = @(
        (Join-Path $env:ProgramFiles "Bambu Studio"),
        (Join-Path ${env:ProgramFiles(x86)} "Bambu Studio"),
        (Join-Path $env:LOCALAPPDATA "Programs\Bambu Studio"),
        (Join-Path $env:LOCALAPPDATA "Bambu Studio")
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path (Join-Path $c "bambu-studio.exe"))) { return $c }
    }
    return $null
}

$dir = Find-BambuDir -Hint $BambuDir
if (-not $dir) {
    Write-Error "Could not locate Bambu Studio. Pass -BambuDir 'C:\Path\To\Bambu Studio'."
    exit 1
}

$exeFile = Join-Path $dir "bambu-studio.exe"
if (-not ((Test-Path $exeFile) -and ((Get-Item $exeFile).Length -lt 1024))) {
    $normDir = [System.IO.Path]::GetFullPath($dir).TrimEnd('\')
    foreach ($proc in (Get-Process -Name "bambu-studio" -ErrorAction SilentlyContinue)) {
        try {
            if (-not $proc.Path -or ([System.IO.Path]::GetFullPath((Split-Path -Parent $proc.Path)).TrimEnd('\') -ieq $normDir)) {
                Write-Error "Please close Bambu Studio before uninstalling the Arabic UI."
                exit 1
            }
        } catch {
            Write-Error "Please close Bambu Studio before uninstalling the Arabic UI."
            exit 1
        }
    }
}

$installerSibling = Join-Path $PSScriptRoot "Install-Arabic.ps1"
if (Test-Path $installerSibling) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installerSibling -BambuDir $dir -Silent -Uninstall
    exit $LASTEXITCODE
}

function Get-FileSha256Local {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return "" }
    return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

function Get-BambuAppVersionLocal {
    param([string]$TargetDir)
    $exe = Join-Path $TargetDir "bambu-studio.exe"
    if (-not (Test-Path $exe)) { return "unknown" }
    try {
        $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
        if ($vi.ProductVersion -and $vi.ProductVersion.Trim()) { return $vi.ProductVersion.Trim() }
        if ($vi.FileVersion -and $vi.FileVersion.Trim())       { return $vi.FileVersion.Trim() }
    } catch {}
    return "unknown"
}

function Test-IsOurHookDllLocal {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return $false }
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $hay = [System.Text.Encoding]::ASCII.GetString($bytes)
        return $hay.Contains("BambuStudio-Arabic runtime hook")
    } catch { return $false }
}

$bambuVersion = Get-BambuAppVersionLocal -TargetDir $dir
$mPath = Join-Path $dir "arabic_manifest.json"
$created = @{}
$modified = @{}
if (Test-Path $mPath) {
    try {
        $rawM = (Get-Content -Raw -Encoding UTF8 $mPath) | ConvertFrom-Json
        if ($rawM.created_files) {
            foreach ($p in $rawM.created_files.PSObject.Properties) { $created[$p.Name] = [string]$p.Value }
        }
        if ($rawM.modified_files) {
            foreach ($p in $rawM.modified_files.PSObject.Properties) {
                $sub = @{}
                foreach ($sp in $p.Value.PSObject.Properties) { $sub[$sp.Name] = [string]$sp.Value }
                $modified[$p.Name] = $sub
            }
        }
    } catch {}
}

foreach ($dllRel in @("version.dll", "dbgeng.dll")) {
    $p = Join-Path $dir $dllRel
    if ((Test-Path $p) -and ($created.ContainsKey($dllRel) -or (Test-IsOurHookDllLocal $p))) {
        Remove-Item -Force -ErrorAction SilentlyContinue $p
    }
}

Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $dir "bambu_arabic.ini")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $dir "resources\i18n\ar")
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $dir "resources\fonts\NotoSansArabic-Regular.ttf")
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $dir "resources\fonts\NotoSansArabic-Bold.ttf")

foreach ($item in @(
    @{ rel = "resources\i18n\tr\BambuStudio.mo"; suf = ".pre_arabic_bak"; strip = $false },
    @{ rel = "resources\web\data\text.js"; suf = ".bak"; strip = $true },
    @{ rel = "resources\web\device_page_html\js\i18n.js"; suf = ".bak"; strip = $true },
    @{ rel = "resources\web\device_page_html\locales\tr_TR.js"; suf = ".pre_arabic_bak"; strip = $false }
)) {
    $t = Join-Path $dir $item.rel
    $bak = "$t$($item.suf)"
    $prev = if ($modified.ContainsKey($item.rel)) { $modified[$item.rel] } else { $null }
    if (Test-Path $bak) {
        $restore = $false
        if (Test-Path $t) {
            $sha = Get-FileSha256Local $t
            if ($prev -and $prev.patched_sha256) {
                $sameVer = (-not $prev.bambu_version -or $prev.bambu_version -eq "unknown" -or $bambuVersion -eq $prev.bambu_version)
                if ($sha -eq $prev.patched_sha256 -and $sameVer) { $restore = $true }
            } elseif ($item.strip -and ((Get-Content -Raw -Encoding UTF8 $t) -match 'BEGIN_BAMBU_ARABIC')) {
                $restore = $true
            }
        }
        if ($restore) {
            Move-Item -Force $bak $t
        } else {
            if ($item.strip -and (Test-Path $t)) {
                $raw = Get-Content -Raw -Encoding UTF8 $t
                $ms = "// BEGIN_BAMBU_ARABIC"; $me = "// END_BAMBU_ARABIC"
                if ($raw -match "(?s)$([regex]::Escape($ms)).*?$([regex]::Escape($me))") {
                    $cln = ($raw -replace "(?s)\s*$([regex]::Escape($ms)).*?$([regex]::Escape($me))\s*", "`n").TrimEnd()
                    [System.IO.File]::WriteAllText($t, $cln + "`n", [System.Text.UTF8Encoding]::new($false))
                }
            }
            Remove-Item -Force -ErrorAction SilentlyContinue $bak
        }
    } elseif ($created.ContainsKey($item.rel) -and (Test-Path $t)) {
        if ((Get-FileSha256Local $t) -eq $created[$item.rel]) { Remove-Item -Force -ErrorAction SilentlyContinue $t }
    }
}

$devLocales = Join-Path $dir "resources\web\device_page_html\locales"
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $devLocales "ar.js"), (Join-Path $devLocales "ar_SA.js")

$hmsDir = Join-Path $dir "resources\hms"
if (Test-Path $hmsDir) {
    Get-ChildItem $hmsDir -Filter "hms_ar_*.json" | Remove-Item -Force -ErrorAction SilentlyContinue
    foreach ($k in $created.Keys) {
        if ($k -like "resources\hms\hms_tr_*.json") {
            $p = Join-Path $dir $k
            if ((Test-Path $p) -and (Get-FileSha256Local $p) -eq $created[$k]) {
                Remove-Item -Force -ErrorAction SilentlyContinue $p
            }
        }
    }
}

Remove-Item -Force -ErrorAction SilentlyContinue $mPath

$conf = Join-Path $env:APPDATA "BambuStudio\BambuStudio.conf"
$langStatePath = "$conf.pre_arabic_lang"
$confBak = "$conf.pre_arabic_bak"
if (Test-Path $conf) {
    $origLang = ""
    if (Test-Path $langStatePath) {
        $origLang = (Get-Content -Raw -Encoding UTF8 $langStatePath).Trim()
    } elseif (Test-Path $confBak) {
        $bakRaw = Get-Content -Raw -Encoding UTF8 $confBak
        if ($bakRaw -match '"language"\s*:\s*"([^"]*)"') {
            $c = $Matches[1]
            if ($c -and $c -ne "ar" -and $c -notmatch '^ar_') { $origLang = $c }
        }
    }
    $raw = Get-Content -Raw -Encoding UTF8 $conf
    if ($raw -match '"language"\s*:\s*"([^"]*)"') {
        $cur = $Matches[1]
        if ($cur -eq "ar" -or $cur -match '^ar_' -or $cur -eq "tr_TR" -or $cur -eq "tr") {
            $targetLang = if ($origLang) { $origLang } else { "en_GB" }
            $raw = [regex]::Replace($raw, '"language"\s*:\s*"[^"]*"', "`"language`": `"$targetLang`"", 1)
            [System.IO.File]::WriteAllText($conf, $raw, [System.Text.UTF8Encoding]::new($false))
        }
    }
}
Remove-Item -Force -ErrorAction SilentlyContinue $langStatePath, $confBak

if (-not $Silent) {
    Write-Host "BambuStudio-Arabic uninstalled cleanly from $dir" -ForegroundColor Green
}
