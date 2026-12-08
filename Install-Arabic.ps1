param(
    [string]$BambuDir = "",
    [switch]$Silent,
    [switch]$Uninstall,
    [switch]$ConfigOnly,
    [switch]$DiagnosticsOnly,
    [switch]$UpdateIfChanged,
    [string]$StatusFile = "",
    [ValidateSet("SegoeUI", "NotoSansArabic", "Tahoma", "Arial", "Custom")]
    [string]$FontPreset = "SegoeUI",
    [string]$CustomFontRegular = "",
    [string]$CustomFontBold = "",
    [double]$FontScale = 1.1,
    [string]$KeywordsFile = "",
    [string]$SetLanguageConfig = "1",
    [string]$WebRtl = "1",
    [string]$BidiShaping = "1",
    [string]$HmsFallback = "1",
    [string]$EnableLogging = "0",
    [string]$AddonEnabled = "1",
    [string]$SafeModeNoDll = "",
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
trap {
    $failureText = $_.Exception.Message
    if ($StatusFile -and (Get-Command Report-InstallProgress -ErrorAction SilentlyContinue)) {
        Report-InstallProgress 0 'Operation failed; see the error details.' 'فشلت العملية؛ راجع تفاصيل الخطأ.' $failureText
    } elseif (-not ($Silent -or $Uninstall -or $ConfigOnly -or $DiagnosticsOnly)) {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($failureText, 'BambuStudio-Arabic', 'OK', 'Error')
    } else { [Console]::Error.WriteLine($failureText) }
    exit 1
}

function Convert-ToBool {
    param([string]$Val, [bool]$Default = $true)
    if ([string]::IsNullOrWhiteSpace($Val)) { return $Default }
    $v = $Val.Trim().TrimStart('$').ToLowerInvariant()
    if ($v -in @("1", "true", "yes", "on")) { return $true }
    if ($v -in @("0", "false", "no", "off")) { return $false }
    return $Default
}

function Get-SmartAppControlState {
    try {
        $ci = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy" -ErrorAction SilentlyContinue
        if ($ci -and $null -ne $ci.VerifiedAndReputablePolicyState) {
            return [int]$ci.VerifiedAndReputablePolicyState
        }
    } catch {}
    return 0
}

function Unblock-PathSafe {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return }
    try { Unblock-File -LiteralPath $Path -ErrorAction SilentlyContinue } catch {}
    try { Remove-Item -LiteralPath $Path -Stream "Zone.Identifier" -Force -ErrorAction SilentlyContinue } catch {}
}

$sacState           = Get-SmartAppControlState
$bSetLanguageConfig = Convert-ToBool $SetLanguageConfig $true
$bWebRtl            = Convert-ToBool $WebRtl $true
$bBidiShaping       = Convert-ToBool $BidiShaping $true
$bHmsFallback       = Convert-ToBool $HmsFallback $true
$bEnableLogging     = Convert-ToBool $EnableLogging $false
$bAddonEnabled      = Convert-ToBool $AddonEnabled $true
$bSafeModeNoDll     = if ([string]::IsNullOrWhiteSpace($SafeModeNoDll)) { ($sacState -eq 1) } else { Convert-ToBool $SafeModeNoDll $false }

# Unblock only known package payloads; never recurse through a source checkout,
# an upstream clone, or unrelated files beside the downloaded package.
foreach ($rel in @('Install-Arabic.ps1','Uninstall-Arabic.ps1','Recovery-Core.ps1','Compatibility.ps1','Diagnostics.ps1',
    'dbgeng.dll','runtime_hook\build\dbgeng.dll','fonts\NotoSansArabic-Regular.ttf','fonts\NotoSansArabic-Bold.ttf',
    'assets\fonts\NotoSansArabic-Regular.ttf','assets\fonts\NotoSansArabic-Bold.ttf')) {
    Unblock-PathSafe (Join-Path $Root $rel)
}

function Find-BambuDir {
    param([string]$Hint)
    if ($Hint -and (Test-Path (Join-Path $Hint "bambu-studio.exe"))) {
        return (Resolve-Path $Hint).Path
    }
    try {
        $proc = Get-Process -Name "bambu-studio" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($proc -and $proc.Path) {
            $pd = Split-Path -Parent $proc.Path
            if (Test-Path (Join-Path $pd "bambu-studio.exe")) { return $pd }
        }
    } catch {}
    $candidates = @(
        "C:\Program Files\Bambu Studio",
        "C:\Program Files (x86)\Bambu Studio",
        (Join-Path $env:LOCALAPPDATA "Programs\Bambu Studio")
    )
    foreach ($c in $candidates) {
        if (Test-Path (Join-Path $c "bambu-studio.exe")) { return $c }
    }
    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    foreach ($rp in $regPaths) {
        $hit = Get-ItemProperty $rp -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -like "*Bambu Studio*" -and $_.InstallLocation } |
            Select-Object -First 1
        if ($hit -and (Test-Path (Join-Path $hit.InstallLocation "bambu-studio.exe"))) {
            return $hit.InstallLocation
        }
    }
    foreach ($ap in @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\bambu-studio.exe",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\bambu-studio.exe"
    )) {
        try {
            $val = (Get-ItemProperty $ap -ErrorAction SilentlyContinue).'(default)'
            if ($val) {
                $ad = Split-Path -Parent ($val.Trim('"'))
                if (Test-Path (Join-Path $ad "bambu-studio.exe")) { return $ad }
            }
        } catch {}
    }
    try {
        $wsh = New-Object -ComObject WScript.Shell
        foreach ($scRoot in @(
            [Environment]::GetFolderPath("Desktop"),
            [Environment]::GetFolderPath("CommonDesktopDirectory"),
            (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"),
            (Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs")
        )) {
            if (-not $scRoot -or -not (Test-Path $scRoot)) { continue }
            $lnk = Get-ChildItem -Path $scRoot -Filter "*Bambu*.lnk" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($lnk) {
                $tp = $wsh.CreateShortcut($lnk.FullName).TargetPath
                if ($tp -and (Test-Path $tp)) {
                    $sd = Split-Path -Parent $tp
                    if (Test-Path (Join-Path $sd "bambu-studio.exe")) { return $sd }
                }
            }
        }
    } catch {}
    return ""
}

function Test-DirNeedsAdmin {
    param([string]$Dir)
    if (-not $Dir -or -not (Test-Path $Dir)) { return $false }
    if (Test-IsAdmin) { return $false }
    $probe = Join-Path $Dir (".ar_write_probe_" + [guid]::NewGuid().ToString("N"))
    try {
        [System.IO.File]::WriteAllText($probe, "")
        Remove-Item -Force -ErrorAction SilentlyContinue $probe
        return $false
    } catch {
        return $true
    }
}

function Test-IsAdmin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
}

function Resolve-PayloadPath {
    param([string[]]$RelativeCandidates)
    foreach ($rel in $RelativeCandidates) {
        $p = Join-Path $Root $rel
        if (Test-Path $p) { return $p }
    }
    return $null
}

function Read-AddonIni {
    $iniPath = Join-Path $env:APPDATA "BambuStudio\arabic_addon.ini"
    $hasIni = Test-Path $iniPath
    $res = @{
        has_file        = $hasIni
        enabled         = $true
        logging         = $false
        bidi_shaping    = $true
        font_scale      = 1.10
        native_fonts    = $true
        native_min_points = 12.0
        font_regular    = "segoeui.ttf"
        font_bold       = "segoeuib.ttf"
        web_rtl         = $true
        safe_mode_nodll = ($sacState -eq 1)
    }
    if ($hasIni) {
        foreach ($line in (Get-Content -Encoding UTF8 $iniPath -ErrorAction SilentlyContinue)) {
            $t = $line.Trim()
            if (-not $t -or $t.StartsWith("#") -or $t.StartsWith(";")) { continue }
            $idx = $t.IndexOf("=")
            if ($idx -lt 1) { continue }
            $k = $t.Substring(0, $idx).Trim()
            $v = $t.Substring($idx + 1).Trim()
            switch ($k) {
                "enabled"         { $res.enabled = ($v -ne "0" -and $v -ne "false") }
                "logging"         { $res.logging = ($v -eq "1" -or $v -eq "true") }
                "bidi_shaping"    { $res.bidi_shaping = ($v -ne "0" -and $v -ne "false") }
                "font_scale"      {
                    $parsed = 1.10
                    if ([double]::TryParse($v, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
                        if ($parsed -ge 0.65 -and $parsed -le 1.80) { $res.font_scale = $parsed }
                    }
                }
                "native_fonts" { $res.native_fonts = ($v -ne "0" -and $v -ne "false") }
                "native_min_points" {
                    $parsedNative = 12.0
                    if ([double]::TryParse($v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$parsedNative) -and $parsedNative -ge 9 -and $parsedNative -le 18) { $res.native_min_points = $parsedNative }
                }
                "font_regular"    { $res.font_regular = $v }
                "font_bold"       { $res.font_bold = $v }
                "web_rtl"         { $res.web_rtl = ($v -ne "0" -and $v -ne "false") }
                "safe_mode_nodll" { $res.safe_mode_nodll = ($v -eq "1" -or $v -eq "true") }
            }
        }
    }
    return $res
}

function Write-AddonIniToPath {
    param(
        [string]$IniPath,
        [bool]$Enabled,
        [bool]$Logging,
        [bool]$Bidi,
        [double]$Scale,
        [string]$FontReg,
        [string]$FontBold,
        [bool]$RtlWeb,
        [bool]$SafeNoDll = $false
    )
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $IniPath) | Out-Null
    $scaleStr = $Scale.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture)
    $nativePrefs = Read-AddonIni
    $content = @(
        "# BambuStudio-Arabic User Preferences"
        "enabled=$(if ($Enabled) { 1 } else { 0 })"
        "logging=$(if ($Logging) { 1 } else { 0 })"
        "bidi_shaping=$(if ($Bidi) { 1 } else { 0 })"
        "font_scale=$scaleStr"
        "native_fonts=$(if ($nativePrefs.native_fonts) { 1 } else { 0 })"
        "native_min_points=$($nativePrefs.native_min_points.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture))"
        "font_regular=$FontReg"
        "font_bold=$FontBold"
        "web_rtl=$(if ($RtlWeb) { 1 } else { 0 })"
        "safe_mode_nodll=$(if ($SafeNoDll) { 1 } else { 0 })"
    ) -join "`r`n"
    Write-ManagedText $IniPath ($content + "`r`n")
}

function Write-AddonIni {
    param(
        [bool]$Enabled,
        [bool]$Logging,
        [bool]$Bidi,
        [double]$Scale,
        [string]$FontReg,
        [string]$FontBold,
        [bool]$RtlWeb,
        [bool]$SafeNoDll = $false
    )
    $iniPath = Join-Path $env:APPDATA "BambuStudio\arabic_addon.ini"
    Write-AddonIniToPath -IniPath $iniPath -Enabled $Enabled -Logging $Logging -Bidi $Bidi -Scale $Scale -FontReg $FontReg -FontBold $FontBold -RtlWeb $RtlWeb -SafeNoDll $SafeNoDll
}

function Get-FontPairForPreset {
    param([string]$Preset, [string]$CustReg, [string]$CustBold)
    switch ($Preset) {
        "SegoeUI"        { return @("segoeui.ttf", "segoeuib.ttf") }
        "NotoSansArabic" { return @("NotoSansArabic-Regular.ttf", "NotoSansArabic-Bold.ttf") }
        "Tahoma"         { return @("tahoma.ttf", "tahomabd.ttf") }
        "Arial"          { return @("arial.ttf", "arialbd.ttf") }
        "Custom"         {
            $b = if ($CustBold) { $CustBold } else { $CustReg }
            return @($CustReg, $b)
        }
    }
    return @("segoeui.ttf", "segoeuib.ttf")
}

function Read-ImGuiAsciiSet {
    $p = Resolve-PayloadPath @("translations\imgui_ascii_keys.json", "imgui_ascii_keys.json")
    if (-not $p) { throw 'Safe Mode English fallback list is missing. Extract the complete package and retry.' }
    $set = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    try {
        $raw = Get-Content -LiteralPath $p -Raw -Encoding UTF8
        if (-not $raw.TrimStart().StartsWith('[')) { throw 'Expected a JSON array.' }
        $arr = $raw | ConvertFrom-Json
        foreach ($key in $arr) {
            if ($key -isnot [string] -or -not $key) { throw 'Invalid fallback key.' }
            [void]$set.Add($key)
        }
        if ($set.Count -eq 0) { throw 'Empty fallback list.' }
    } catch { throw 'Safe Mode English fallback list is invalid. Extract the complete package and retry.' }
    return ,$set
}

function Test-SafeModeFallbackKey {
    param([string]$OriginalKey, [Collections.Generic.HashSet[string]]$EnglishKeys)
    if (-not $OriginalKey -or $null -eq $EnglishKeys) { return $false }
    $payload = $OriginalKey
    $context = $payload.IndexOf([char]4)
    if ($context -ge 0) { $payload = $payload.Substring($context + 1) }
    $forms = $payload.Split([char]0)
    return ($EnglishKeys.Contains($OriginalKey) -or $EnglishKeys.Contains($forms[0]) -or
        ($forms.Length -gt 1 -and $EnglishKeys.Contains($forms[1])))
}

function Get-SafeModeEnglishTranslation {
    param([string]$OriginalKey)
    $payload = $OriginalKey
    $context = $payload.IndexOf([char]4)
    if ($context -ge 0) { $payload = $payload.Substring($context + 1) }
    $forms = $payload.Split([char]0)
    if ($forms.Length -eq 1) { return $forms[0] }
    # Retain the catalog's six-form Arabic rule for other native Arabic messages.
    # English fallback uses singular only for n=1, plural for every other category.
    return (@($forms[1], $forms[0], $forms[1], $forms[1], $forms[1], $forms[1]) -join ([string][char]0))
}

function Get-DefaultKeywordsPath {
    return (Join-Path $env:APPDATA "BambuStudio\arabic_keywords.json")
}

function Read-GlossaryData {
    $gp = Resolve-PayloadPath @("translations\keywords_glossary.json", "keywords_glossary.json")
    if (-not $gp) { return $null }
    return ((Get-Content -Raw -Encoding UTF8 $gp) | ConvertFrom-Json)
}

function Read-UserKeywords {
    param([string]$Path = "")
    if (-not $Path) { $Path = Get-DefaultKeywordsPath }
    $map = @{}
    if ($Path -and (Test-Path $Path)) {
        try {
            $obj = (Get-Content -Raw -Encoding UTF8 $Path) | ConvertFrom-Json
            if ($obj -and $obj.PSObject.Properties) {
                foreach ($p in $obj.PSObject.Properties) {
                    $optVal = if ($p.Value.option) { [string]$p.Value.option } else { "default" }
                    $custVal = if ($p.Value.custom) { [string]$p.Value.custom } else { "" }
                    $map[$p.Name] = @{ option = $optVal; custom = $custVal }
                }
            }
        } catch {}
    }
    return $map
}

function Save-UserKeywords {
    param([hashtable]$Choices, [string]$Path = "")
    if (-not $Path) { $Path = Get-DefaultKeywordsPath }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    $out = [ordered]@{}
    foreach ($k in ($Choices.Keys | Sort-Object)) {
        $c = $Choices[$k]
        $out[$k] = [ordered]@{ option = [string]$c.option; custom = [string]$c.custom }
    }
    $json = $out | ConvertTo-Json -Depth 4
    Write-ManagedText $Path ($json + "`r`n")
    return $Path
}

function Add-ArabicDefinite {
    param([string]$Word)
    if (-not $Word) { return "" }
    $w = $Word.Trim()
    if ($w -match '^[A-Za-z0-9]') { return $w }
    if ($w -match '\s' -or $w.StartsWith([string][char]0x0627 + [char]0x0644)) { return $w }
    return ([string][char]0x0627 + [char]0x0644 + $w)
}

function Sanitize-KeywordTerm {
    param([string]$Word)
    if (-not $Word) { return "" }
    # Remove control/format/syntax chars that could corrupt printf/gettext placeholders or JSON/JS
    $clean = ($Word -replace '[\r\n\t\0"\\{}%$<>]', '').Trim()
    $clean = ($clean -replace '\s{2,}', ' ').Trim()
    if ($clean.Length -gt 60) { $clean = $clean.Substring(0, 60).Trim() }
    return $clean
}

function Parse-CustomKeywordForms {
    param([string]$CustomText)
    $t = if ($CustomText) { $CustomText.Trim() } else { "" }
    if (-not $t) { return $null }
    # Support '/', '\', or '|' as singular/plural separator
    $parts = @($t -split '[/\\|]' | ForEach-Object { Sanitize-KeywordTerm $_ } | Where-Object { $_ })
    if ($parts.Count -eq 0) { return $null }
    $sg = $parts[0]
    $pl = if ($parts.Count -ge 2) { $parts[1] } else { $sg }
    return @{
        sg    = $sg
        al_sg = (Add-ArabicDefinite $sg)
        pl    = $pl
        al_pl = (Add-ArabicDefinite $pl)
    }
}

function Get-CliticMapForBase {
    param([string]$Base)
    if (-not $Base) { return @{ bare = ""; w = ""; b = ""; l = ""; k = "" } }
    if ($Base -match '^[A-Za-z0-9]') {
        return @{
            bare = $Base
            w    = ([char]0x0648 + " " + $Base)
            b    = ([char]0x0628 + [char]0x0640 + " " + $Base)
            l    = ([char]0x0644 + [char]0x0640 + " " + $Base)
            k    = ([char]0x0643 + [char]0x0640 + " " + $Base)
        }
    }
    $al  = [string][char]0x0627 + [char]0x0644
    $all = $al + [char]0x0644
    $lForm = if ($Base.StartsWith($all)) {
        $Base.Substring(1)
    } elseif ($Base.StartsWith($al)) {
        [char]0x0644 + $Base.Substring(1)
    } else {
        [char]0x0644 + $Base
    }
    return @{
        bare = $Base
        w    = ([char]0x0648 + $Base)
        b    = ([char]0x0628 + $Base)
        l    = $lForm
        k    = ([char]0x0643 + $Base)
    }
}

function Get-KeywordSlots {
    param([string]$Sg, [string]$AlSg, [string]$Pl, [string]$AlPl)
    $mSg   = Get-CliticMapForBase $Sg
    $mAlSg = Get-CliticMapForBase $AlSg
    $mPl   = Get-CliticMapForBase $Pl
    $mAlPl = Get-CliticMapForBase $AlPl
    return @{
        sg      = $mSg.bare;   w_sg    = $mSg.w;    b_sg    = $mSg.b;    l_sg    = $mSg.l;    k_sg    = $mSg.k
        al_sg   = $mAlSg.bare; w_al_sg = $mAlSg.w;  b_al_sg = $mAlSg.b;  l_al_sg = $mAlSg.l;  k_al_sg = $mAlSg.k
        pl      = $mPl.bare;   w_pl    = $mPl.w;    b_pl    = $mPl.b;    l_pl    = $mPl.l
        al_pl   = $mAlPl.bare; w_al_pl = $mAlPl.w;  b_al_pl = $mAlPl.b;  l_al_pl = $mAlPl.l
    }
}

function Build-KeywordReplacer {
    param([object]$Glossary, [hashtable]$Choices)
    if (-not $Glossary -or -not $Choices -or $Choices.Count -eq 0) { return $null }
    $findMap = [System.Collections.Generic.Dictionary[string, string]]::new()
    $scopedBuckets = [System.Collections.Generic.Dictionary[string, object]]::new()
    foreach ($kw in $Glossary.keywords) {
        if (-not $Choices.ContainsKey($kw.id)) { continue }
        $ch = $Choices[$kw.id]
        $optId = if ($ch.option) { [string]$ch.option } else { "default" }
        if ($optId -eq "default") { continue }

        $forms = $null
        if ($optId -eq "custom") {
            $forms = Parse-CustomKeywordForms ([string]$ch.custom)
        } else {
            $matched = $kw.options | Where-Object { $_.id -eq $optId } | Select-Object -First 1
            if ($matched) {
                $forms = @{ sg = $matched.sg; al_sg = $matched.al_sg; pl = $matched.pl; al_pl = $matched.al_pl }
            }
        }
        if (-not $forms) { continue }

        $slots = Get-KeywordSlots -Sg $forms.sg -AlSg $forms.al_sg -Pl $forms.pl -AlPl $forms.al_pl
        $kwWhenEn = if ($kw.when_en) { [string]$kw.when_en } else { "" }
        foreach ($r in $kw.rules) {
            $rep = $null
            if ($r.template) {
                $t = [string]$r.template
                foreach ($sk in $slots.Keys) {
                    $t = $t.Replace("{$sk}", $slots[$sk])
                }
                $rep = $t
            } elseif ($r.slot -and $slots.ContainsKey($r.slot)) {
                $rep = $slots[$r.slot]
            }
            if (-not ($rep -and $rep -ne $r.find)) { continue }
            $whenEn = if ($r.when_en) { [string]$r.when_en } else { $kwWhenEn }
            if ($whenEn) {
                if (-not $scopedBuckets.ContainsKey($whenEn)) {
                    $scopedBuckets[$whenEn] = [System.Collections.Generic.Dictionary[string, string]]::new()
                }
                $bucket = $scopedBuckets[$whenEn]
                if (-not $bucket.ContainsKey($r.find)) {
                    $bucket[$r.find] = $rep
                }
            } else {
                if (-not $findMap.ContainsKey($r.find)) {
                    $findMap[$r.find] = $rep
                }
            }
        }
    }
    if ($findMap.Count -eq 0 -and $scopedBuckets.Count -eq 0) { return $null }
    $rx = $null
    if ($findMap.Count -gt 0) {
        $ordered = @($findMap.Keys | Sort-Object { $_.Length } -Descending)
        $escaped = ($ordered | ForEach-Object { [regex]::Escape($_) }) -join "|"
        $pat = "(?<![\u0621-\u064A])(?:" + $escaped + ")(?![\u0621-\u064A])"
        $rx = [regex]::new($pat, [System.Text.RegularExpressions.RegexOptions]::Compiled)
    }
    $scopedList = @()
    foreach ($whenEnKey in $scopedBuckets.Keys) {
        $sMap = $scopedBuckets[$whenEnKey]
        if ($sMap.Count -eq 0) { continue }
        $sOrdered = @($sMap.Keys | Sort-Object { $_.Length } -Descending)
        $sEscaped = ($sOrdered | ForEach-Object { [regex]::Escape($_) }) -join "|"
        $sPat = "(?<![\u0621-\u064A])(?:" + $sEscaped + ")(?![\u0621-\u064A])"
        $sRuleRx = [regex]::new($sPat, [System.Text.RegularExpressions.RegexOptions]::Compiled)
        $sWhenRx = [regex]::new($whenEnKey, [System.Text.RegularExpressions.RegexOptions]::Compiled)
        $sEval = [System.Text.RegularExpressions.MatchEvaluator]({
            param($m)
            if ($sMap.ContainsKey($m.Value)) { return $sMap[$m.Value] }
            return $m.Value
        }.GetNewClosure())
        $scopedList += @{
            WhenRx = $sWhenRx
            RuleRx = $sRuleRx
            Map    = $sMap
            Eval   = $sEval
        }
    }
    return @{ Regex = $rx; Map = $findMap; Scoped = $scopedList }
}

function Invoke-KeywordReplaceText {
    param([string]$Text, [hashtable]$Replacer, [switch]$JsonSafe)
    if (-not $Replacer -or -not $Replacer.Regex -or -not $Text) { return $Text }
    if ($Text -notmatch "[\u0621-\u064A]") { return $Text }
    $map = $Replacer.Map
    $escapeJson = [bool]$JsonSafe
    $ev = [System.Text.RegularExpressions.MatchEvaluator]({
        param($m)
        if ($map.ContainsKey($m.Value)) {
            $v = $map[$m.Value]
            if ($escapeJson) {
                $v = $v.Replace('\', '\\').Replace('"', '\"')
            }
            return $v
        }
        return $m.Value
    }.GetNewClosure())
    return $Replacer.Regex.Replace($Text, $ev)
}

function Export-CustomizedMo {
    param(
        [string]$SrcMo,
        [string]$DstMo,
        [hashtable]$Replacer,
        [System.Collections.Generic.HashSet[string]]$KeepEnglishKeys = $null
    )
    $hasKeepEn = ($null -ne $KeepEnglishKeys -and $KeepEnglishKeys.Count -gt 0)
    if (-not $Replacer -and -not $hasKeepEn) {
        Copy-Item -Force $SrcMo $DstMo
        return 0
    }
    $raw = [System.IO.File]::ReadAllBytes($SrcMo)
    $magic = [BitConverter]::ToUInt32($raw, 0)
    if ($magic -ne [uint32]2500072158) {
        Copy-Item -Force $SrcMo $DstMo
        return 0
    }
    $count = [BitConverter]::ToInt32($raw, 8)
    $origTblOff = [BitConverter]::ToInt32($raw, 12)
    $transTblOff = [BitConverter]::ToInt32($raw, 16)
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $rx = if ($Replacer) { $Replacer.Regex } else { $null }
    $eval = $null
    if ($Replacer) {
        $map = $Replacer.Map
        $eval = [System.Text.RegularExpressions.MatchEvaluator]({
            param($m)
            if ($map.ContainsKey($m.Value)) { return $map[$m.Value] }
            return $m.Value
        }.GetNewClosure())
    }

    $origBlobs = [byte[][]]::new($count)
    $transBlobs = [byte[][]]::new($count)
    $changedEntries = 0

    for ($i = 0; $i -lt $count; $i++) {
        $oLen = [BitConverter]::ToInt32($raw, $origTblOff + $i * 8)
        $oPtr = [BitConverter]::ToInt32($raw, $origTblOff + $i * 8 + 4)
        $tLen = [BitConverter]::ToInt32($raw, $transTblOff + $i * 8)
        $tPtr = [BitConverter]::ToInt32($raw, $transTblOff + $i * 8 + 4)

        $ob = [byte[]]::new($oLen)
        if ($oLen -gt 0) { [Buffer]::BlockCopy($raw, $oPtr, $ob, 0, $oLen) }
        $origBlobs[$i] = $ob

        if ($oLen -eq 0 -or $tLen -eq 0) {
            $tb = [byte[]]::new($tLen)
            if ($tLen -gt 0) { [Buffer]::BlockCopy($raw, $tPtr, $tb, 0, $tLen) }
            $transBlobs[$i] = $tb
        } elseif ($hasKeepEn -and (Test-SafeModeFallbackKey ($utf8.GetString($raw, $oPtr, $oLen)) $KeepEnglishKeys)) {
            # Safe Mode only: source-backed English bypasses Arabic keyword customization.
            # Gettext context/plural separators must not leak into rendered text.
            $english = Get-SafeModeEnglishTranslation ($utf8.GetString($raw, $oPtr, $oLen))
            $transBlobs[$i] = $utf8.GetBytes($english)
            $changedEntries++
        } else {
            $tStr = $utf8.GetString($raw, $tPtr, $tLen)
            $hasScoped = ($Replacer -and $Replacer.Scoped -and $Replacer.Scoped.Count -gt 0)
            if (($rx -or $hasScoped) -and $tStr -match "[\u0621-\u064A]") {
                $origStr = $utf8.GetString($raw, $oPtr, $oLen)
                $newStr = Convert-KeywordMessage $origStr $tStr $Replacer
                if ($newStr -ne $tStr) { $changedEntries++ }
                $transBlobs[$i] = $utf8.GetBytes($newStr)
            } else {
                $tb = [byte[]]::new($tLen)
                [Buffer]::BlockCopy($raw, $tPtr, $tb, 0, $tLen)
                $transBlobs[$i] = $tb
            }
        }
    }

    $newOrigTblOff = 28
    $newTransTblOff = 28 + $count * 8
    $origDataStart = $newTransTblOff + $count * 8
    $origTotalLen = 0
    for ($i = 0; $i -lt $count; $i++) { $origTotalLen += $origBlobs[$i].Length + 1 }
    $transDataStart = $origDataStart + $origTotalLen

    $ms = [System.IO.MemoryStream]::new($transDataStart + $raw.Length)
    $bw = [System.IO.BinaryWriter]::new($ms)
    $bw.Write([uint32]2500072158)
    $bw.Write([uint32]0)
    $bw.Write([uint32]$count)
    $bw.Write([uint32]$newOrigTblOff)
    $bw.Write([uint32]$newTransTblOff)
    $bw.Write([uint32]0)
    $bw.Write([uint32]0)

    $cur = $origDataStart
    for ($i = 0; $i -lt $count; $i++) {
        $len = $origBlobs[$i].Length
        $bw.Write([uint32]$len)
        $bw.Write([uint32]$cur)
        $cur += $len + 1
    }
    $cur = $transDataStart
    for ($i = 0; $i -lt $count; $i++) {
        $len = $transBlobs[$i].Length
        $bw.Write([uint32]$len)
        $bw.Write([uint32]$cur)
        $cur += $len + 1
    }
    for ($i = 0; $i -lt $count; $i++) {
        $bw.Write($origBlobs[$i])
        $bw.Write([byte]0)
    }
    for ($i = 0; $i -lt $count; $i++) {
        $bw.Write($transBlobs[$i])
        $bw.Write([byte]0)
    }
    $bw.Flush()
    [System.IO.File]::WriteAllBytes($DstMo, $ms.ToArray())
    $bw.Dispose()
    $ms.Dispose()
    return $changedEntries
}

. (Join-Path $Root "Recovery-Core.ps1")
. (Join-Path $Root "Compatibility.ps1")

function Convert-KeywordMessage {
    param([string]$Source, [string]$Translation, [hashtable]$Replacer)
    $result = $Translation
    if (-not $Replacer) { return $result }
    if ($Replacer.Regex) { $result = Invoke-KeywordReplaceText $result $Replacer }
    foreach ($scope in $Replacer.Scoped) {
        if ($scope.WhenRx.IsMatch($Source)) { $result = $scope.RuleRx.Replace($result, $scope.Eval) }
    }
    return $result
}

function Get-PreviewCatalogSamples {
    param([hashtable]$Choices)
    $path = Resolve-PayloadPath @('translations\BambuStudio.mo', 'BambuStudio.mo')
    $raw = [IO.File]::ReadAllBytes($path)
    $count = [BitConverter]::ToUInt32($raw, 8)
    $orig = [BitConverter]::ToUInt32($raw, 12); $trans = [BitConverter]::ToUInt32($raw, 16)
    $wanted = @('Seam', 'Extruder', 'Objects', 'Boldness', 'Layer height', 'Top surface')
    $map = @{}; $utf8 = [Text.Encoding]::UTF8
    $replacer = Build-KeywordReplacer (Read-GlossaryData) $Choices
    for ($i = 0; $i -lt $count; $i++) {
        $key = $utf8.GetString($raw, [BitConverter]::ToUInt32($raw, $orig + 8*$i + 4), [BitConverter]::ToUInt32($raw, $orig + 8*$i))
        if ($wanted -contains $key) {
            $value = $utf8.GetString($raw, [BitConverter]::ToUInt32($raw, $trans + 8*$i + 4), [BitConverter]::ToUInt32($raw, $trans + 8*$i))
            $map[$key] = Convert-KeywordMessage $key $value $replacer
        }
    }
    return @($wanted | ForEach-Object { if ($map.ContainsKey($_)) { "$($_): $($map[$_])" } })
}

function Publish-CustomizedCatalog {
    param([string]$TargetDir, [string]$RelPath, [string]$Source, [hashtable]$Replacer,
        [hashtable]$Manifest, [string]$Version, [System.Collections.Generic.HashSet[string]]$KeepEnglish = $null)
    $temp = Join-Path $script:ArabicTransaction.stage ('.catalog-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [void](Export-CustomizedMo -SrcMo $Source -DstMo $temp -Replacer $Replacer -KeepEnglishKeys $KeepEnglish)
        Publish-AddonBytes $TargetDir $RelPath ([IO.File]::ReadAllBytes($temp)) $Manifest $Version
    } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force } }
}

function Test-IsBackupOrVerificationFailure {
    param([string]$Message)
    if (-not $Message) { return $false }
    return ($Message -match '(?i)Invalid recovery manifest|Missing or changed backup|Untracked backup|Damaged transaction snapshot|Invalid recovery journal|File changed outside the interrupted operation|recovery journal|Private snapshot permissions|unrelated dbgeng\.dll|Unsupported manifest schema|Invalid backup record|Invalid created-file hash|Invalid installation mode')
}

function Invoke-InstallCore {
    param(
        [string]$TargetDir,
        [string]$Preset,
        [string]$CustReg,
        [string]$CustBold,
        [double]$Scale,
        [bool]$UseArConf,
        [bool]$UseWebRtl,
        [bool]$UseBidi,
        [bool]$UseHms,
        [bool]$UseLog,
        [bool]$UseEnabled,
        [string]$KwJsonPath = "",
        [bool]$UseSafeNoDll = $false,
        [bool]$UseForce = $false
    )

    if (-not $TargetDir -or -not (Test-Path (Join-Path $TargetDir "bambu-studio.exe"))) {
        throw "Bambu Studio installation was not found at '$TargetDir'."
    }
    if (Test-BambuRunningInDir $TargetDir) {
        throw "Bambu Studio is currently running. Please close it before installing."
    }

    Report-InstallProgress 5 'Checking files and preparing recovery...' 'جارٍ فحص الملفات وتجهيز الاسترجاع...'
    Start-AddonTransaction $TargetDir -Force:$UseForce
    try {
    $dllSrc = Resolve-PayloadPath @("runtime_hook\build\dbgeng.dll", "dbgeng.dll")
    $moSrc  = Resolve-PayloadPath @("translations\BambuStudio.mo", "BambuStudio.mo")
    if (-not $UseSafeNoDll) {
        $moSrc = Resolve-PayloadPath @("translations\BambuStudio_full.mo", "BambuStudio_full.mo")
        if (-not $moSrc) { throw "Full Mode catalog is missing. Extract the complete current package, or run tools/build_full_mode_catalog.py in a source checkout." }
    }
    $fontsSrc = Resolve-PayloadPath @("assets\fonts", "fonts")
    $webJson  = Resolve-PayloadPath @("translations\web_text_ar.json", "web_text_ar.json")
    $devJson  = Resolve-PayloadPath @("translations\device_page_html_ar.json", "device_page_html_ar.json")

    if (-not $moSrc -or (-not $UseSafeNoDll -and -not $dllSrc)) {
        throw "Required package files (dbgeng.dll / BambuStudio.mo) were not found in '$Root'."
    }

    $bambuVersion = Get-BambuAppVersion -TargetDir $TargetDir
    try {
        $manifest = Read-InstallManifest -TargetDir $TargetDir
    } catch {
        if (-not $UseForce) { throw }
        $mPath = Get-ManifestPath $TargetDir
        if (Test-Path -LiteralPath $mPath) { Remove-ManagedFile $mPath }
        $manifest = @{ schema_version = 2; addon_version = '1.4.0'; bambu_version = ''; bambu_dll_sha256 = ''; mode = ''; created_files = @{}; modified_files = @{} }
    }
    if ($UseForce) {
        Reset-ConflictingStateForForceInstall -TargetDir $TargetDir -Manifest $manifest -UseSafeNoDll $UseSafeNoDll
    }
    $manifest.bambu_version = $bambuVersion
    $manifest.bambu_dll_sha256 = Get-FileSha256 (Join-Path $TargetDir "BambuStudio.dll")
    $manifest.mode = if ($UseSafeNoDll) { "safe_nodll" } else { "full" }

    $glossaryData = Read-GlossaryData
    $userKw = Read-UserKeywords -Path $KwJsonPath
    $kwReplacer = Build-KeywordReplacer -Glossary $glossaryData -Choices $userKw

    Report-InstallProgress 15 'Applying the selected installation mode...' 'جارٍ تطبيق وضع التثبيت المحدد...'
    # 1. Runtime hook DLL (ownership-safe cleanup of legacy version.dll or owned dbgeng.dll)
    Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath "version.dll" -Manifest $manifest -AllowHookSignature $true
    $dstDll = Join-Path $TargetDir "dbgeng.dll"
    if ($UseSafeNoDll) {
        Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath "dbgeng.dll" -Manifest $manifest -AllowHookSignature $true
    } else {
        if ((Test-Path $dstDll) -and -not $manifest.created_files.ContainsKey("dbgeng.dll") -and -not (Test-IsOurHookDll $dstDll)) {
            throw "An unrelated dbgeng.dll already exists in '$TargetDir'. Remove it manually or choose Safe Mode (No DLL)."
        }
        Unblock-PathSafe $dllSrc
        Copy-ManagedFile $dllSrc $dstDll
        Unblock-PathSafe $dstDll
        if (-not (Test-Path $dstDll)) {
            throw "dbgeng.dll was removed immediately after copying (likely by Antivirus / Windows Defender). Please enable Safe Mode (No DLL) or add an exclusion for '$TargetDir'."
        }
        $manifest.created_files["dbgeng.dll"] = Get-FileSha256 $dstDll
    }

    Report-InstallProgress 25 'Preparing translations and English fallbacks...' 'جارٍ تجهيز الترجمة والنصوص الإنجليزية البديلة...'
    # 2. Arabic .mo catalog (compiled with user keyword preferences)
    $i18nArRel = "resources\i18n\ar\BambuStudio.mo"
    $i18nAr = Join-Path $TargetDir "resources\i18n\ar"
    New-Item -ItemType Directory -Force -Path $i18nAr | Out-Null
    $arMoPath = Join-Path $TargetDir $i18nArRel
    Publish-CustomizedCatalog $TargetDir $i18nArRel $moSrc $kwReplacer $manifest $bambuVersion

    $trMoRel = "resources\i18n\tr\BambuStudio.mo"
    $i18nTrMo = Join-Path $TargetDir $trMoRel
    if ($UseSafeNoDll) {
        $imguiSet = Read-ImGuiAsciiSet
        Publish-CustomizedCatalog $TargetDir $trMoRel $moSrc $kwReplacer $manifest $bambuVersion $imguiSet
    } else {
        Restore-ModifiedFileBackup $TargetDir $trMoRel ".pre_arabic_bak" $manifest $bambuVersion
    }

    Report-InstallProgress 45 'Copying bundled fonts...' 'جارٍ نسخ الخطوط المرفقة...'
    # 3. Bundled Arabic fonts
    if ($fontsSrc) {
        $targetFonts = Join-Path $TargetDir "resources\fonts"
        New-Item -ItemType Directory -Force -Path $targetFonts | Out-Null
        foreach ($fn in @("NotoSansArabic-Regular.ttf", "NotoSansArabic-Bold.ttf")) {
            $fp = Join-Path $fontsSrc $fn
            if (Test-Path $fp) {
                $relFont = "resources\fonts\$fn"
                $dstFont = Join-Path $targetFonts $fn
                Publish-AddonBytes $TargetDir $relFont ([IO.File]::ReadAllBytes($fp)) $manifest $bambuVersion
            }
        }
    }

    Report-InstallProgress 55 'Updating Home and Device translations...' 'جارٍ تحديث ترجمة الصفحة الرئيسية والأجهزة...'
    # 4. Web UI & RTL injection
    $resourcesDir = Join-Path $TargetDir "resources"
    $markerStart = "// BEGIN_BAMBU_ARABIC"
    $markerEnd   = "// END_BAMBU_ARABIC"
    $rtlBoolJs   = if ($UseWebRtl) { "true" } else { "false" }

    if ($webJson) {
        $textJsRel = "resources\web\data\text.js"
        $textJs = Join-Path $TargetDir $textJsRel
        if (Test-Path $textJs) {
            $bakInfo = Prepare-ModifiedFileBackup -TargetDir $TargetDir -RelPath $textJsRel -BackupSuffix ".bak" -Manifest $manifest -BambuVersion $bambuVersion -IsMarkerFile $true
            $baseFile = if (Test-Path $bakInfo.bak) { $bakInfo.bak } else { $textJs }
            $content = Get-Content -Raw -Encoding UTF8 $baseFile
            if ($content -match "(?s)$([regex]::Escape($markerStart)).*?$([regex]::Escape($markerEnd))") {
                $content = ($content -replace "(?s)\s*$([regex]::Escape($markerStart)).*?$([regex]::Escape($markerEnd))\s*", "`n").TrimEnd()
            }
            $arJsonRaw = Invoke-KeywordReplaceText -Text (Get-Content -Raw -Encoding UTF8 $webJson) -Replacer $kwReplacer -JsonSafe
            $safeMatchJs = if ($UseSafeNoDll) { "|| lang.toLowerCase().indexOf('tr') === 0" } else { "" }
            $safeLangMap = if ($UseSafeNoDll) { "  LangText['tr'] = merged;`n  LangText['tr_TR'] = merged;" } else { "" }
            $inject = @"

$markerStart
(function() {
  if (typeof LangText === 'undefined') return;
  var enBase = LangText['en'] || {};
  var arData = $arJsonRaw;
  var merged = {};
  for (var k in enBase) { if (Object.prototype.hasOwnProperty.call(enBase, k)) merged[k] = enBase[k]; }
  for (var k in arData) { if (Object.prototype.hasOwnProperty.call(arData, k) && arData[k]) merged[k] = arData[k]; }
  LangText['ar'] = merged;
  LangText['ar_SA'] = merged;
  LangText['ar_EG'] = merged;
$safeLangMap
  if (typeof TranslatePage === 'function' && !TranslatePage.__bambuArWrapped) {
    var origTranslatePage = TranslatePage;
    TranslatePage = function() {
      origTranslatePage.apply(this, arguments);
      var lang = (typeof GetQueryString === 'function' ? GetQueryString('lang') : null) || localStorage.getItem('BambuStudio_Lang') || '';
      if ($rtlBoolJs && lang && (lang.toLowerCase().indexOf('ar') === 0 $safeMatchJs)) {
        document.documentElement.dir = 'rtl';
        document.documentElement.lang = 'ar';
      } else {
        document.documentElement.dir = 'ltr';
      }
    };
    TranslatePage.__bambuArWrapped = true;
  }
})();
$markerEnd
"@
            Write-ManagedText $textJs ($content.TrimEnd() + "`n" + $inject)
            $manifest.modified_files[$textJsRel] = @{
                backup_rel     = $bakInfo.backup_rel
                backup_sha256  = $bakInfo.backup_sha
                patched_sha256 = Get-FileSha256 $textJs
                bambu_version  = $bambuVersion
            }
        }
    }

    if ($devJson) {
        $devLocales = Join-Path $resourcesDir "web\device_page_html\locales"
        if (Test-Path $devLocales) {
            $devRaw = Invoke-KeywordReplaceText -Text (Get-Content -Raw -Encoding UTF8 $devJson) -Replacer $kwReplacer -JsonSafe
            foreach ($code in @("ar", "ar_SA")) {
                $relLoc = "resources\web\device_page_html\locales\$code.js"
                $outPath = Join-Path $TargetDir $relLoc
                $jsBody = "// Generated by BambuStudio-Arabic.`nwindow.BBL.i18n.register(`"$code`", $devRaw);`n"
                Publish-AddonBytes $TargetDir $relLoc ([Text.UTF8Encoding]::new($false).GetBytes($jsBody)) $manifest $bambuVersion
            }
            $trDevRel = "resources\web\device_page_html\locales\tr_TR.js"
            $trDev = Join-Path $TargetDir $trDevRel
            if ($UseSafeNoDll) {
                $jsBody = "// Generated by BambuStudio-Arabic (Safe Mode).`nwindow.BBL.i18n.register(`"tr_TR`", $devRaw);`n"
                Publish-AddonBytes $TargetDir $trDevRel ([Text.UTF8Encoding]::new($false).GetBytes($jsBody)) $manifest $bambuVersion
            } else {
                Restore-ModifiedFileBackup -TargetDir $TargetDir -RelPath $trDevRel -BackupSuffix ".pre_arabic_bak" -Manifest $manifest -CurrentBambuVersion $bambuVersion
            }
        }
        $devI18nRel = "resources\web\device_page_html\js\i18n.js"
        $devI18nJs = Join-Path $TargetDir $devI18nRel
        if (Test-Path $devI18nJs) {
            $bakInfo = Prepare-ModifiedFileBackup -TargetDir $TargetDir -RelPath $devI18nRel -BackupSuffix ".bak" -Manifest $manifest -BambuVersion $bambuVersion -IsMarkerFile $true
            $baseFile = if (Test-Path $bakInfo.bak) { $bakInfo.bak } else { $devI18nJs }
            $c = Get-Content -Raw -Encoding UTF8 $baseFile
            if ($c -match "(?s)$([regex]::Escape($markerStart)).*?$([regex]::Escape($markerEnd))") {
                $c = ($c -replace "(?s)\s*$([regex]::Escape($markerStart)).*?$([regex]::Escape($markerEnd))\s*", "`n").TrimEnd()
            }
            $devSafeCheck = if ($UseSafeNoDll) { "|| l.toLowerCase().indexOf('tr') === 0" } else { "" }
            $rtlHook = @"

$markerStart
(function() {
  if (!window.BBL || !window.BBL.i18n) return;
  var origInit = window.BBL.i18n.init;
  window.BBL.i18n.init = function() {
    return origInit().then(function() {
      var l = window.BBL.i18n.language || '';
      if ($rtlBoolJs && (l.toLowerCase().indexOf('ar') === 0 $devSafeCheck)) {
        document.documentElement.dir = 'rtl';
        document.documentElement.lang = 'ar';
      }
    });
  };
})();
$markerEnd
"@
            Write-ManagedText $devI18nJs ($c.TrimEnd() + "`n" + $rtlHook)
            $manifest.modified_files[$devI18nRel] = @{
                backup_rel     = $bakInfo.backup_rel
                backup_sha256  = $bakInfo.backup_sha
                patched_sha256 = Get-FileSha256 $devI18nJs
                bambu_version  = $bambuVersion
            }
        }
    }

    Report-InstallProgress 80 'Updating printer error messages...' 'جارٍ تحديث رسائل أخطاء الطابعة...'
    # 5. HMS fallback JSONs (only own newly created files; preserve pre-existing stock hms_tr_*.json)
    $hmsDir = Join-Path $resourcesDir "hms"
    if ($UseHms -and (Test-Path $hmsDir)) {
        Get-ChildItem $hmsDir -Filter "hms_en_*.json" | ForEach-Object {
            $arName = $_.Name -replace "^hms_en_", "hms_ar_"
            $dstRel = "resources\hms\$arName"
            $dst = Join-Path $TargetDir $dstRel
            if (-not (Test-Path $dst) -or $manifest.created_files.ContainsKey($dstRel)) {
                $raw = Get-Content -Raw -Encoding UTF8 $_.FullName
                $patched = $raw -replace '"en"\s*:\s*\{', '"ar":{'
                Publish-AddonBytes $TargetDir $dstRel ([Text.UTF8Encoding]::new($false).GetBytes($patched)) $manifest $bambuVersion
            }
            $trName = $_.Name -replace "^hms_en_", "hms_tr_"
            $trRel = "resources\hms\$trName"
            $dstTr = Join-Path $TargetDir $trRel
            if ($UseSafeNoDll) {
                if (-not (Test-Path $dstTr) -or $manifest.created_files.ContainsKey($trRel)) {
                    $raw = Get-Content -Raw -Encoding UTF8 $_.FullName
                    $patched = $raw -replace '"en"\s*:\s*\{', '"tr":{'
                    Publish-AddonBytes $TargetDir $trRel ([Text.UTF8Encoding]::new($false).GetBytes($patched)) $manifest $bambuVersion
                }
            } else {
                Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath $trRel -Manifest $manifest -RequireHashMatch $true
            }
        }
    } elseif (-not $UseSafeNoDll -and (Test-Path $hmsDir)) {
        foreach ($k in @($manifest.created_files.Keys)) {
            if ($k -like "resources\hms\hms_tr_*.json") {
                Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath $k -Manifest $manifest -RequireHashMatch $true
            }
        }
    }

    Report-InstallProgress 90 'Saving preferences and recovery records...' 'جارٍ حفظ التفضيلات وسجل الاسترجاع...'
    # 6. System-wide defaults in <BambuDir>\bambu_arabic.ini + per-user preferences in %APPDATA%
    $pair = Get-FontPairForPreset -Preset $Preset -CustReg $CustReg -CustBold $CustBold
    $iniPath = Join-Path $TargetDir "bambu_arabic.ini"
    $stagedIni = Join-Path $script:ArabicTransaction.stage ".defaults.tmp"
    Write-AddonIniToPath -IniPath $stagedIni -Enabled $UseEnabled -Logging $UseLog -Bidi $UseBidi -Scale $Scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $UseWebRtl -SafeNoDll $UseSafeNoDll
    Publish-AddonBytes $TargetDir "bambu_arabic.ini" ([IO.File]::ReadAllBytes($stagedIni)) $manifest $bambuVersion
    Remove-Item -LiteralPath $stagedIni -Force
    Write-AddonIni -Enabled $UseEnabled -Logging $UseLog -Bidi $UseBidi -Scale $Scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $UseWebRtl -SafeNoDll $UseSafeNoDll
    Write-InstallManifest -TargetDir $TargetDir -Manifest $manifest

    if ($UseArConf) {
        $confLang = if ($UseSafeNoDll) { "tr_TR" } else { "ar" }
        Set-BambuLanguageConf -UseArabic $true -LangCode $confLang
    }
    Report-InstallProgress 95 'Finalizing installation...' 'جارٍ إتمام التثبيت...'
    Complete-AddonTransaction
    Report-InstallProgress 100 'Installation completed.' 'اكتمل التثبيت.'
    } catch {
        $failure = $_
        Report-InstallProgress 0 'Installation failed; restoring previous files...' 'فشل التثبيت؛ جارٍ استعادة الملفات السابقة...'
        try { Undo-AddonTransaction } catch { throw "Installation failed; recovery journal retained: $($_.Exception.Message)" }
        throw $failure
    }
}

function Report-InstallProgress {
    param([int]$Percent, [string]$English, [string]$Arabic = '', [string]$ErrorText = '')
    $Percent = [Math]::Max(0, [Math]::Min(100, $Percent))
    if ($StatusFile) {
        # Advisory UI data only. Success is determined by the worker's exit code.
        try {
            $json = @{ percent = $Percent; english = $English; arabic = $Arabic; error = $ErrorText } | ConvertTo-Json -Compress
            [IO.File]::WriteAllText(($StatusFile + '.tmp'), $json, [Text.UTF8Encoding]::new($false))
            Move-Item -LiteralPath ($StatusFile + '.tmp') -Destination $StatusFile -Force
        } catch { } # Progress reporting must never interrupt installation/recovery.
    }
    if ($script:uiBusy -and $script:installProgress) {
        $script:installProgress.Style = 'Continuous'
        $script:installProgress.Value = $Percent
        $script:installStatus.Text = if ($uiLang -eq 'ar' -and $Arabic) { $Arabic } else { $English }
        [Windows.Forms.Application]::DoEvents()
    }
}

function Read-WorkerProgress {
    param([string]$Path)
    try {
        $state = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($state.percent -isnot [int] -or $state.percent -lt 0 -or $state.percent -gt 100) { return }
        Report-InstallProgress $state.percent ([string]$state.english) ([string]$state.arabic)
        return $state
    } catch { } # A locked/incomplete advisory status file is retried on the next tick.
}

function Run-ElevatedAction {
    param([string[]]$ExtraArgs)
    $channel = Join-Path ([IO.Path]::GetTempPath()) ('bambu_progress_' + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($channel) | Out-Null
    $path = Join-Path $channel 'status.json'
    $proc = $null
    try {
        $argParts = @('-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $Root 'Install-Arabic.ps1')`"") + $ExtraArgs + @('-StatusFile', "`"$path`"")
        Report-InstallProgress 2 'Waiting for administrator approval...' 'بانتظار موافقة صلاحيات المسؤول...'
        $proc = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList ($argParts -join ' ') -PassThru
        while (-not $proc.WaitForExit(100)) {
            [void](Read-WorkerProgress $path)
            if ($script:uiBusy) { [Windows.Forms.Application]::DoEvents() }
        }
        $proc.WaitForExit()
        $state = Read-WorkerProgress $path
        $rc = $proc.ExitCode
        if ($rc -ne 0 -and $state -and $state.error) { throw [string]$state.error }
        return $rc
    } finally {
        if ($proc) { $proc.Dispose() }
        $resolved = [IO.Path]::GetFullPath($channel)
        if ($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\') -and
            (Split-Path -Leaf $resolved) -match '^bambu_progress_[a-f0-9]{32}$') {
            Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}


function Get-BambuSyncState {
    param([string]$TargetDir)
    $res = @{
        has_manifest     = $false
        needs_update     = $false
        reason           = 'not-installed'
        recorded_version = ''
        current_version  = 'unknown'
        recorded_dll_sha = ''
        current_dll_sha  = ''
        mode             = ''
    }
    if (-not $TargetDir -or -not (Test-Path -LiteralPath (Join-Path $TargetDir 'bambu-studio.exe'))) {
        return $res
    }
    $res.current_version = Get-BambuAppVersion -TargetDir $TargetDir
    $res.current_dll_sha = Get-FileSha256 (Join-Path $TargetDir 'BambuStudio.dll')
    $mPath = Get-ManifestPath $TargetDir
    if (-not (Test-Path -LiteralPath $mPath)) { return $res }
    try {
        $m = Read-InstallManifest -TargetDir $TargetDir
        $res.has_manifest = $true
        $res.recorded_version = [string]$m.bambu_version
        $res.recorded_dll_sha = [string]$m.bambu_dll_sha256
        $res.mode = [string]$m.mode
        if ($res.recorded_dll_sha -and $res.current_dll_sha -and ($res.recorded_dll_sha -ine $res.current_dll_sha)) {
            $res.needs_update = $true
            $res.reason = 'dll-changed'
        } elseif ($res.recorded_version -and $res.recorded_version -ne 'unknown' -and $res.current_version -ne 'unknown' -and ($res.recorded_version -ne $res.current_version)) {
            $res.needs_update = $true
            $res.reason = 'version-changed'
        } else {
            $res.reason = 'up-to-date'
        }
    } catch {
        $res.reason = 'manifest-invalid'
    }
    return $res
}

# --- Headless / Silent / Elevated Execution Path ---
$detectedDir = Find-BambuDir -Hint $BambuDir
if ($DiagnosticsOnly) {
    . (Join-Path $Root 'Diagnostics.ps1')
    Get-AddonDiagnostics $detectedDir
    exit 0
}

if ($UpdateIfChanged) {
    if (-not $detectedDir) {
        Write-Error "Could not locate Bambu Studio installation. Pass -BambuDir 'C:\Path\To\Bambu Studio'."
        exit 1
    }
    $syncState = Get-BambuSyncState -TargetDir $detectedDir
    if (-not $syncState.has_manifest) {
        Write-Host "No previous BambuStudio-Arabic manifest found in $detectedDir; skipping auto-sync." -ForegroundColor Yellow
        exit 0
    }
    if (-not $syncState.needs_update) {
        Write-Host "BambuStudio-Arabic is already up to date ($($syncState.current_version); no Bambu Studio update detected)." -ForegroundColor Green
        exit 0
    }
    Write-Host "Detected Bambu Studio update ($($syncState.reason): $($syncState.recorded_version) -> $($syncState.current_version)). Re-applying saved Arabic settings..." -ForegroundColor Cyan
    $savedIni = Read-AddonIni
    if (-not $PSBoundParameters.ContainsKey('FontPreset')) {
        if ($savedIni.font_regular -match 'NotoSansArabic') { $FontPreset = 'NotoSansArabic' }
        elseif ($savedIni.font_regular -match 'tahoma') { $FontPreset = 'Tahoma' }
        elseif ($savedIni.font_regular -match 'arial') { $FontPreset = 'Arial' }
        elseif ($savedIni.font_regular -and $savedIni.font_regular -notmatch 'segoe') {
            $FontPreset = 'Custom'
            $CustomFontRegular = $savedIni.font_regular
            $CustomFontBold = $savedIni.font_bold
        } else { $FontPreset = 'SegoeUI' }
    }
    if (-not $PSBoundParameters.ContainsKey('FontScale')) { $FontScale = $savedIni.font_scale }
    if (-not $PSBoundParameters.ContainsKey('WebRtl')) { $bWebRtl = $savedIni.web_rtl }
    if (-not $PSBoundParameters.ContainsKey('BidiShaping')) { $bBidiShaping = $savedIni.bidi_shaping }
    if (-not $PSBoundParameters.ContainsKey('EnableLogging')) { $bEnableLogging = $savedIni.logging }
    if (-not $PSBoundParameters.ContainsKey('AddonEnabled')) { $bAddonEnabled = $savedIni.enabled }
    if ([string]::IsNullOrWhiteSpace($SafeModeNoDll)) {
        $bSafeModeNoDll = if ($syncState.mode -eq 'safe_nodll' -or $sacState -eq 1) { $true } elseif ($syncState.mode -eq 'full') { $false } else { $savedIni.safe_mode_nodll }
    }
    $Silent = $true
}

if ($Silent -or $Uninstall -or $ConfigOnly) {
    if ($ConfigOnly) {
        $pair = Get-FontPairForPreset -Preset $FontPreset -CustReg $CustomFontRegular -CustBold $CustomFontBold
        Write-AddonIni -Enabled $bAddonEnabled -Logging $bEnableLogging -Bidi $bBidiShaping -Scale $FontScale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $bWebRtl -SafeNoDll $bSafeModeNoDll
        if ($bSetLanguageConfig) {
            $confLang = if ($bSafeModeNoDll) { "tr_TR" } else { "ar" }
            Set-BambuLanguageConf -UseArabic $true -LangCode $confLang
        }
        Write-Host "Preferences saved to $env:APPDATA\BambuStudio\arabic_addon.ini" -ForegroundColor Green
        exit 0
    }

    if (-not $detectedDir) {
        Write-Error "Could not locate Bambu Studio installation. Pass -BambuDir 'C:\Path\To\Bambu Studio'."
        exit 1
    }

    $needsAdmin = Test-DirNeedsAdmin $detectedDir
    if ($needsAdmin -and -not (Test-IsAdmin)) {
        # Persist user-level preferences in invoking user's %APPDATA% before UAC elevation
        if ($Uninstall) {
            # Restore invoking profile only after successful uninstall.
        } else {
            $pair = Get-FontPairForPreset -Preset $FontPreset -CustReg $CustomFontRegular -CustBold $CustomFontBold
            Write-AddonIni -Enabled $bAddonEnabled -Logging $bEnableLogging -Bidi $bBidiShaping -Scale $FontScale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $bWebRtl -SafeNoDll $bSafeModeNoDll
            $confLang = if ($bSafeModeNoDll) { "tr_TR" } else { "ar" }

        }
        $fwd = @("-BambuDir", "`"$detectedDir`"", "-Silent")
        if ($Force) { $fwd += "-Force" }
        if ($Uninstall) {
            $fwd += "-Uninstall"
        } else {
            $fwd += @(
                "-FontPreset", $FontPreset,
                "-FontScale", $FontScale.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture),
                "-SetLanguageConfig", "0",
                "-WebRtl", $(if ($bWebRtl) { "1" } else { "0" }),
                "-BidiShaping", $(if ($bBidiShaping) { "1" } else { "0" }),
                "-HmsFallback", $(if ($bHmsFallback) { "1" } else { "0" }),
                "-EnableLogging", $(if ($bEnableLogging) { "1" } else { "0" }),
                "-AddonEnabled", $(if ($bAddonEnabled) { "1" } else { "0" }),
                "-SafeModeNoDll", $(if ($bSafeModeNoDll) { "1" } else { "0" })
            )
            if ($CustomFontRegular) { $fwd += @("-CustomFontRegular", "`"$CustomFontRegular`"") }
            if ($CustomFontBold)    { $fwd += @("-CustomFontBold", "`"$CustomFontBold`"") }
            $kwSrcPath = if ($KeywordsFile) { $KeywordsFile } else { Get-DefaultKeywordsPath }
            if ($kwSrcPath -and (Test-Path $kwSrcPath)) { $fwd += @("-KeywordsFile", "`"$kwSrcPath`"") }
        }
        $rc = Run-ElevatedAction -ExtraArgs $fwd
        if ($rc -eq 0 -and $Uninstall) { Restore-BambuLanguageConf }
        if ($rc -eq 0 -and -not $Uninstall -and $bSetLanguageConfig) { Set-BambuLanguageConf -UseArabic $true -LangCode $(if ($bSafeModeNoDll) { "tr_TR" } else { "ar" }) }
        exit $rc
    }

    $versionSummary = Get-BambuVersionSummary $detectedDir
    Write-Host "Installed Bambu Studio: $($versionSummary.installed); latest tested: $($versionSummary.latest_tested); compatibility: $($versionSummary.state)"
    if ($Uninstall) {
        Report-InstallProgress 10 'Restoring verified backups and removing owned files...' 'جارٍ استعادة النسخ الموثوقة وإزالة ملفات الإضافة...'
        Invoke-UninstallCore -TargetDir $detectedDir -Force:$Force
        Report-InstallProgress 100 'Uninstall completed.' 'اكتملت الإزالة.'
        Write-Host "Uninstall finished. Any unresolved files/backups remain recorded in arabic_manifest.json at $detectedDir" -ForegroundColor Green
    } else {
        Invoke-InstallCore -TargetDir $detectedDir -Preset $FontPreset -CustReg $CustomFontRegular -CustBold $CustomFontBold `
            -Scale $FontScale -UseArConf $bSetLanguageConfig -UseWebRtl $bWebRtl -UseBidi $bBidiShaping `
            -UseHms $bHmsFallback -UseLog $bEnableLogging -UseEnabled $bAddonEnabled -KwJsonPath $KeywordsFile -UseSafeNoDll $bSafeModeNoDll -UseForce ([bool]$Force)
        Write-Host "BambuStudio-Arabic installed successfully into $detectedDir" -ForegroundColor Green
    }
    exit 0
}

# --- Interactive WinForms Installer & Preferences GUI ---
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

if (-not (Resolve-PayloadPath @("translations\BambuStudio.mo", "BambuStudio.mo"))) {
    [System.Windows.Forms.MessageBox]::Show(
        "يرجى فك ضغط جميع ملفات الحزمة (Extract All) إلى مجلد عادي قبل تشغيل المثبّت.`r`n`r`nPlease extract all files from the ZIP archive before running Install-Arabic.",
        "BambuStudio-Arabic", "OK", "Warning"
    ) | Out-Null
    exit 1
}

$curIni = Read-AddonIni
$glossaryData = Read-GlossaryData
$curKwChoices = Read-UserKeywords
$uiLang = "ar" # Default to Arabic with 1-click toggle to English

$bgDark    = [System.Drawing.Color]::FromArgb(30, 32, 36)
$cardBg    = [System.Drawing.Color]::FromArgb(40, 43, 48)
$rowAltBg  = [System.Drawing.Color]::FromArgb(35, 38, 43)
$inputRoBg = [System.Drawing.Color]::FromArgb(32, 34, 38)
$fgText    = [System.Drawing.Color]::FromArgb(240, 242, 245)
$fgMuted   = [System.Drawing.Color]::FromArgb(165, 172, 182)
$accent    = [System.Drawing.Color]::FromArgb(0, 174, 66)
$btnGray   = [System.Drawing.Color]::FromArgb(62, 66, 74)
$btnRed    = [System.Drawing.Color]::FromArgb(176, 54, 54)

$form = New-Object System.Windows.Forms.Form
$form.Text = "BambuStudio-Arabic — Installer & Preferences"
$form.Size = New-Object System.Drawing.Size(690, 816)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.BackColor = $bgDark
$form.ForeColor = $fgText
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

# Header
$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Location = New-Object System.Drawing.Point(20, 12)
$lblTitle.Size = New-Object System.Drawing.Size(525, 28)
$lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
$lblTitle.ForeColor = $accent
$lblTitle.UseMnemonic = $false
$form.Controls.Add($lblTitle)

$lblSub = New-Object System.Windows.Forms.Label
$lblSub.Location = New-Object System.Drawing.Point(20, 42)
$lblSub.Size = New-Object System.Drawing.Size(525, 20)
$lblSub.ForeColor = $fgMuted
$lblSub.UseMnemonic = $false
$form.Controls.Add($lblSub)

$btnLangToggle = New-Object System.Windows.Forms.Button
$btnLangToggle.Location = New-Object System.Drawing.Point(556, 16)
$btnLangToggle.Size = New-Object System.Drawing.Size(102, 30)
$btnLangToggle.FlatStyle = "Flat"
$btnLangToggle.BackColor = $btnGray
$btnLangToggle.ForeColor = $fgText
$form.Controls.Add($btnLangToggle)

# Tab Control
$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Location = New-Object System.Drawing.Point(18, 68)
$tabs.Size = New-Object System.Drawing.Size(640, 562)
$tabs.Padding = New-Object System.Drawing.Point(12, 4)
$form.Controls.Add($tabs)

$tabGeneral = New-Object System.Windows.Forms.TabPage
$tabGeneral.BackColor = $bgDark
$tabGeneral.ForeColor = $fgText
[void]$tabs.TabPages.Add($tabGeneral)

$tabKeywords = New-Object System.Windows.Forms.TabPage
$tabKeywords.BackColor = $bgDark
$tabKeywords.ForeColor = $fgText
[void]$tabs.TabPages.Add($tabKeywords)

$tabTextHelper = New-Object System.Windows.Forms.TabPage
$tabTextHelper.BackColor = $bgDark
$tabTextHelper.ForeColor = $fgText
[void]$tabs.TabPages.Add($tabTextHelper)

# --- TAB 1: Installation Folder & Font Preferences ---
$grpPath = New-Object System.Windows.Forms.GroupBox
$grpPath.Location = New-Object System.Drawing.Point(10, 6)
$grpPath.Size = New-Object System.Drawing.Size(602, 160)
$grpPath.ForeColor = $fgText
$tabGeneral.Controls.Add($grpPath)

$txtPath = New-Object System.Windows.Forms.TextBox
$txtPath.Location = New-Object System.Drawing.Point(16, 22)
$txtPath.Size = New-Object System.Drawing.Size(467, 25)
$txtPath.BackColor = $cardBg
$txtPath.ForeColor = $fgText
$txtPath.Text = $detectedDir
$grpPath.Controls.Add($txtPath)

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Location = New-Object System.Drawing.Point(492, 20)
$btnBrowse.Size = New-Object System.Drawing.Size(94, 27)
$btnBrowse.FlatStyle = "Flat"
$btnBrowse.BackColor = $btnGray
$grpPath.Controls.Add($btnBrowse)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(16, 94)
$lblStatus.Size = New-Object System.Drawing.Size(414, 60)
$lblStatus.ForeColor = $fgMuted
$grpPath.Controls.Add($lblStatus)
$lblVersions = New-Object System.Windows.Forms.Label
$lblVersions.SetBounds(16, 52, 570, 38)
$lblVersions.Font = New-Object Drawing.Font('Segoe UI', 9, [Drawing.FontStyle]::Bold)
$grpPath.Controls.Add($lblVersions)

$btnKillApp = New-Object System.Windows.Forms.Button
$btnKillApp.Location = New-Object System.Drawing.Point(438, 114)
$btnKillApp.Size = New-Object System.Drawing.Size(148, 28)
$btnKillApp.FlatStyle = "Flat"
$btnKillApp.BackColor = $btnRed
$btnKillApp.Visible = $false
$grpPath.Controls.Add($btnKillApp)

$grpPrefs = New-Object System.Windows.Forms.GroupBox
$grpPrefs.Location = New-Object System.Drawing.Point(10, 172)
$grpPrefs.Size = New-Object System.Drawing.Size(602, 360)
$grpPrefs.ForeColor = $fgText
$tabGeneral.Controls.Add($grpPrefs)

function New-FontEntry {
    param(
        [string]$Display,
        [string]$Preset,
        [string]$File,
        [string]$Family,
        [bool]$NativeOk,
        [string]$ScopeLabel,
        [string]$PayloadFile = "",
        [bool]$IsBrowse = $false
    )
    $o = [pscustomobject]@{
        Display     = $Display
        Preset      = $Preset
        File        = $File
        Family      = $Family
        NativeOk    = $NativeOk
        ScopeLabel  = $ScopeLabel
        PayloadFile = $PayloadFile
        IsBrowse    = $IsBrowse
    }
    $o | Add-Member -MemberType ScriptMethod -Name ToString -Value { return $this.Display } -Force
    return $o
}

function Get-AvailableArabicFonts {
    $list = [Collections.Generic.List[object]]::new()
    $notoPayload = Resolve-PayloadPath @('assets\fonts\NotoSansArabic-Regular.ttf', 'fonts\NotoSansArabic-Regular.ttf')
    $list.Add((New-FontEntry -Display 'Segoe UI (Default / Recommended)' -Preset 'SegoeUI' -File 'segoeui.ttf' -Family 'Segoe UI' -NativeOk $true -ScopeLabel 'UI+3D'))
    $list.Add((New-FontEntry -Display 'Noto Sans Arabic' -Preset 'NotoSansArabic' -File 'NotoSansArabic-Regular.ttf' -Family 'Noto Sans Arabic' -NativeOk $false -ScopeLabel '3D' -PayloadFile $(if ($notoPayload) { $notoPayload } else { '' })))
    $list.Add((New-FontEntry -Display 'Tahoma (Classic)' -Preset 'Tahoma' -File 'tahoma.ttf' -Family 'Tahoma' -NativeOk $true -ScopeLabel 'UI+3D'))
    $list.Add((New-FontEntry -Display 'Arial' -Preset 'Arial' -File 'arial.ttf' -Family 'Arial' -NativeOk $true -ScopeLabel 'UI+3D'))

    $builtinFamilies = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($bf in @('Segoe UI', 'Noto Sans Arabic', 'Tahoma', 'Arial')) { [void]$builtinFamilies.Add($bf) }

    $discovered = [Collections.Generic.List[object]]::new()
    try {
        Add-Type -AssemblyName PresentationCore -ErrorAction Stop
        $fontsDir = Join-Path $env:WINDIR 'Fonts'
        $localFonts = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($rp in @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts', 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts')) {
            $props = Get-ItemProperty $rp -ErrorAction SilentlyContinue
            if (-not $props) { continue }
            foreach ($p in $props.PSObject.Properties) {
                if ($p.Name -match '^PS') { continue }
                $rawFile = [string]$p.Value
                if ($rawFile -notmatch '\.ttf$') { continue }
                if ($p.Name -match '\b(Bold|Italic|Oblique|Light|Semilight|Semibold|Black|Condensed|Narrow)\b') { continue }
                $full = if ([IO.Path]::IsPathRooted($rawFile)) { $rawFile } else { Join-Path $fontsDir $rawFile }
                if (-not (Test-Path -LiteralPath $full)) {
                    $alt = Join-Path $localFonts (Split-Path -Leaf $rawFile)
                    if (Test-Path -LiteralPath $alt) { $full = $alt } else { continue }
                }
                try {
                    $gt = [Windows.Media.GlyphTypeface]::new([Uri]::new($full))
                    $cmap = $gt.CharacterToGlyphMap
                    if ($cmap.ContainsKey(0x0627) -and $cmap.ContainsKey(0x0628) -and $cmap.ContainsKey(0x0644) -and $cmap.ContainsKey(0x0645) -and $cmap.ContainsKey(0x0639) -and $cmap.ContainsKey(0xFEB1)) {
                        $fam = $gt.FamilyNames[[Globalization.CultureInfo]::GetCultureInfo('en-US')]
                        if (-not $fam) { $fam = ($gt.FamilyNames.Values | Select-Object -First 1) }
                        if ($fam -and -not $builtinFamilies.Contains($fam) -and $seen.Add($fam)) {
                            $discovered.Add((New-FontEntry -Display $fam -Preset 'Custom' -File $full -Family $fam -NativeOk $false -ScopeLabel '3D' -PayloadFile $full))
                        }
                    }
                } catch {}
            }
        }
    } catch {}
    foreach ($df in ($discovered | Sort-Object Family | Select-Object -First 36)) { $list.Add($df) }
    $list.Add((New-FontEntry -Display 'Custom TTF...' -Preset 'Custom' -File '' -Family '' -NativeOk $false -ScopeLabel 'TTF' -IsBrowse $true))
    return $list
}

$script:fontItems = Get-AvailableArabicFonts
$script:comboFontCache = @{}
$script:comboFontCollections = [Collections.Generic.List[object]]::new()
$script:inlinePreviewFonts = $null
$script:inlinePreviewOwnedFont = $null
$script:confirmedNonNativeFontKey = ''

function Get-FontForPreviewEntry {
    param($Entry, [float]$SizePt = 10.5)
    $key = "$($Entry.Family)|$($Entry.File)|$SizePt"
    if ($script:comboFontCache.ContainsKey($key)) { return $script:comboFontCache[$key] }
    $created = $null
    try {
        if ($Entry -and $Entry.PayloadFile -and (Test-Path -LiteralPath $Entry.PayloadFile)) {
            $pfc = New-Object Drawing.Text.PrivateFontCollection
            $pfc.AddFontFile($Entry.PayloadFile)
            $script:comboFontCollections.Add($pfc)
            if ($pfc.Families.Count -gt 0) {
                $fam = $pfc.Families[0]
                if ($fam.IsStyleAvailable([Drawing.FontStyle]::Regular)) {
                    $created = [Drawing.Font]::new($fam, $SizePt, [Drawing.FontStyle]::Regular)
                } elseif ($fam.IsStyleAvailable([Drawing.FontStyle]::Bold)) {
                    $created = [Drawing.Font]::new($fam, $SizePt, [Drawing.FontStyle]::Bold)
                }
            }
        } elseif ($Entry -and $Entry.Family) {
            $created = [Drawing.Font]::new($Entry.Family, $SizePt, [Drawing.FontStyle]::Regular)
        }
    } catch {}
    if (-not $created) { $created = [Drawing.Font]::new('Segoe UI', $SizePt) }
    $script:comboFontCache[$key] = $created
    return $created
}

$lblFont = New-Object System.Windows.Forms.Label
$lblFont.Location = New-Object System.Drawing.Point(16, 26)
$lblFont.Size = New-Object System.Drawing.Size(210, 22)
$grpPrefs.Controls.Add($lblFont)

$cmbFont = New-Object System.Windows.Forms.ComboBox
$cmbFont.Location = New-Object System.Drawing.Point(232, 23)
$cmbFont.Size = New-Object System.Drawing.Size(242, 25)
$cmbFont.DropDownStyle = "DropDownList"
$cmbFont.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawVariable
$cmbFont.ItemHeight = 22
$cmbFont.DropDownWidth = 430
$cmbFont.MaxDropDownItems = 10
$cmbFont.BackColor = $cardBg
$cmbFont.ForeColor = $fgText
foreach ($fi in $script:fontItems) { [void]$cmbFont.Items.Add($fi) }

$initFontIdx = 0
if ($curIni.font_regular -match "NotoSansArabic") { $initFontIdx = 1 }
elseif ($curIni.font_regular -match "tahoma") { $initFontIdx = 2 }
elseif ($curIni.font_regular -match "arial") { $initFontIdx = 3 }
elseif ($curIni.font_regular -and $curIni.font_regular -notmatch "segoe") {
    $matchedIdx = -1
    for ($i = 4; $i -lt ($script:fontItems.Count - 1); $i++) {
        $cand = $script:fontItems[$i]
        if ($cand.File -ieq $curIni.font_regular -or ([IO.Path]::GetFileName($cand.File) -ieq [IO.Path]::GetFileName($curIni.font_regular))) {
            $matchedIdx = $i; break
        }
    }
    $initFontIdx = if ($matchedIdx -ge 0) { $matchedIdx } else { $script:fontItems.Count - 1 }
}
$cmbFont.SelectedIndex = $initFontIdx
$grpPrefs.Controls.Add($cmbFont)

$cmbFont.Add_MeasureItem({
    param($sender, $e)
    if ($e.Index -ge 0) { $e.ItemHeight = 30 }
})

$cmbFont.Add_DrawItem({
    param($sender, $e)
    if ($e.Index -lt 0 -or $e.Index -ge $sender.Items.Count) { return }
    $item = $sender.Items[$e.Index]
    $isEdit = ($e.State -band [System.Windows.Forms.DrawItemState]::ComboBoxEdit) -ne 0
    $isSel = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
    $bg = if (-not $sender.Enabled) { $inputRoBg } elseif ($isSel -and -not $isEdit) { [System.Drawing.Color]::FromArgb(26, 118, 60) } else { $cardBg }
    $fg = if ($sender.Enabled) { $fgText } else { $fgMuted }
    $brushBg = [System.Drawing.SolidBrush]::new($bg)
    $brushFg = [System.Drawing.SolidBrush]::new($fg)
    $brushBadge = [System.Drawing.SolidBrush]::new($(if ($item.NativeOk) { [System.Drawing.Color]::FromArgb(130, 224, 170) } else { [System.Drawing.Color]::FromArgb(245, 200, 110) }))
    $sfLeft = [System.Drawing.StringFormat]::new()
    $sfLeft.Alignment = [System.Drawing.StringAlignment]::Near
    $sfLeft.LineAlignment = [System.Drawing.StringAlignment]::Center
    $sfLeft.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
    $sfLeft.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
    $sfRight = [System.Drawing.StringFormat]::new([System.Drawing.StringFormatFlags]::DirectionRightToLeft -bor [System.Drawing.StringFormatFlags]::NoWrap)
    $sfRight.Alignment = [System.Drawing.StringAlignment]::Near
    $sfRight.LineAlignment = [System.Drawing.StringAlignment]::Center
    try {
        $e.Graphics.FillRectangle($brushBg, $e.Bounds)
        $e.Graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $uiFontSmall = Get-FontForPreviewEntry ([pscustomobject]@{ Family = 'Segoe UI'; File = 'segoeui.ttf'; PayloadFile = '' }) 8.5
        if ($isEdit) {
            $rectLeft = [System.Drawing.RectangleF]::new($e.Bounds.X + 4, $e.Bounds.Y, [Math]::Max(40, $e.Bounds.Width - 102), $e.Bounds.Height)
            $e.Graphics.DrawString($item.Display, $uiFontSmall, $brushFg, $rectLeft, $sfLeft)
            if (-not $item.IsBrowse) {
                $pvFont = Get-FontForPreviewEntry $item 9.5
                $rectRight = [System.Drawing.RectangleF]::new($e.Bounds.X + $e.Bounds.Width - 96, $e.Bounds.Y, 90, $e.Bounds.Height)
                $e.Graphics.DrawString('بامبو لاب', $pvFont, $brushFg, $rectRight, $sfRight)
            }
        } else {
            $leftW = [Math]::Max(80, $e.Bounds.Width - 208)
            $rectLeft = [System.Drawing.RectangleF]::new($e.Bounds.X + 6, $e.Bounds.Y, $leftW, $e.Bounds.Height)
            $e.Graphics.DrawString($item.Display, $uiFontSmall, $brushFg, $rectLeft, $sfLeft)
            $rectBadge = [System.Drawing.RectangleF]::new($e.Bounds.X + 8 + $leftW, $e.Bounds.Y, 54, $e.Bounds.Height)
            $e.Graphics.DrawString("[$($item.ScopeLabel)]", $uiFontSmall, $brushBadge, $rectBadge, $sfLeft)
            if (-not $item.IsBrowse) {
                $pvFont = Get-FontForPreviewEntry $item 10.5
                $rectRight = [System.Drawing.RectangleF]::new($e.Bounds.X + $e.Bounds.Width - 144, $e.Bounds.Y, 136, $e.Bounds.Height)
                $e.Graphics.DrawString('برنامج بامبو لاب', $pvFont, $brushFg, $rectRight, $sfRight)
            }
        }
    } finally {
        $brushBg.Dispose(); $brushFg.Dispose(); $brushBadge.Dispose(); $sfLeft.Dispose(); $sfRight.Dispose()
    }
})

$btnPickFont = New-Object System.Windows.Forms.Button
$btnPickFont.Location = New-Object System.Drawing.Point(482, 22)
$btnPickFont.Size = New-Object System.Drawing.Size(94, 26)
$btnPickFont.FlatStyle = "Flat"
$btnPickFont.BackColor = $btnGray
$btnPickFont.Text = "TTF..."
$btnPickFont.Enabled = ($cmbFont.SelectedItem -and $cmbFont.SelectedItem.IsBrowse)
$grpPrefs.Controls.Add($btnPickFont)

$script:pickedCustomTtf = if ($cmbFont.SelectedItem -and $cmbFont.SelectedItem.IsBrowse) { $curIni.font_regular } else { "" }

$lblCustomFontPath = New-Object System.Windows.Forms.Label
$lblCustomFontPath.Location = New-Object System.Drawing.Point(232, 50)
$lblCustomFontPath.Size = New-Object System.Drawing.Size(344, 16)
$lblCustomFontPath.ForeColor = $fgMuted
$lblCustomFontPath.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$lblCustomFontPath.AutoEllipsis = $true
$lblCustomFontPath.Text = if ($cmbFont.SelectedItem -and $cmbFont.SelectedItem.IsBrowse) { $script:pickedCustomTtf } elseif ($cmbFont.SelectedItem) { $cmbFont.SelectedItem.File } else { "" }
$grpPrefs.Controls.Add($lblCustomFontPath)

$lblScale = New-Object System.Windows.Forms.Label
$lblScale.Location = New-Object System.Drawing.Point(16, 73)
$lblScale.Size = New-Object System.Drawing.Size(210, 22)
$grpPrefs.Controls.Add($lblScale)

$cmbScale = New-Object System.Windows.Forms.ComboBox
$cmbScale.Location = New-Object System.Drawing.Point(232, 70)
$cmbScale.Size = New-Object System.Drawing.Size(175, 25)
$cmbScale.DropDownStyle = "DropDownList"
$cmbScale.BackColor = $cardBg
$cmbScale.ForeColor = $fgText
$scaleValues = @("0.75", "0.85", "0.95", "1.00", "1.10", "1.20", "1.30", "1.40", "1.50", "1.60")
[void]$cmbScale.Items.AddRange(@("75%", "85%", "95%", "100%", "110% (Default)", "120%", "130%", "140%", "150%", "160%"))
$scaleIdx = [Array]::IndexOf($scaleValues, $curIni.font_scale.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture))
$cmbScale.SelectedIndex = if ($scaleIdx -ge 0) { $scaleIdx } else { 4 }
$grpPrefs.Controls.Add($cmbScale)

$lblFontScopeInfo = New-Object System.Windows.Forms.Label
$lblFontScopeInfo.Location = New-Object System.Drawing.Point(412, 73)
$lblFontScopeInfo.Size = New-Object System.Drawing.Size(170, 20)
$lblFontScopeInfo.ForeColor = [System.Drawing.Color]::FromArgb(130, 224, 170)
$lblFontScopeInfo.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$grpPrefs.Controls.Add($lblFontScopeInfo)

$lblInlineFontPreview = New-Object System.Windows.Forms.Label
$lblInlineFontPreview.Location = New-Object System.Drawing.Point(16, 100)
$lblInlineFontPreview.Size = New-Object System.Drawing.Size(560, 40)
$lblInlineFontPreview.BackColor = $bgDark
$lblInlineFontPreview.ForeColor = $fgText
$lblInlineFontPreview.BorderStyle = 'FixedSingle'
$lblInlineFontPreview.UseCompatibleTextRendering = $true
$lblInlineFontPreview.UseMnemonic = $false
$lblInlineFontPreview.TextAlign = 'MiddleCenter'
$lblInlineFontPreview.RightToLeft = 'Yes'
$grpPrefs.Controls.Add($lblInlineFontPreview)

function Confirm-FontCompatibilityWarning {
    param([switch]$SkipIfConfirmed)
    if ($chkSafeNoDll.Checked) { return $true }
    $sel = $cmbFont.SelectedItem
    if (-not $sel -or $sel.NativeOk) { return $true }
    if ($sel.IsBrowse -and -not $script:pickedCustomTtf) { return $true }
    $key = "$($sel.Preset)|$($sel.File)|$($script:pickedCustomTtf)"
    if ($SkipIfConfirmed -and $script:confirmedNonNativeFontKey -eq $key) { return $true }
    $fontLabel = if ($sel.IsBrowse -and $script:pickedCustomTtf) { [IO.Path]::GetFileName($script:pickedCustomTtf) } else { $sel.Display }
    $warnMsg = if ($uiLang -eq 'ar') {
        "تحذير توافق الخط ($fontLabel):`n`nهذا الخط قد لا يعمل بشكل صحيح في جميع نوافذ البرنامج (مثل نوافذ AMS وإرسال الطباعة)، وقد يسبب قصّاً في النصوص أو مشاكل عرض؛ لذلك تواصل نوافذ ويندوز الأصلية استخدام Segoe UI بينما يُستخدم هذا الخط في واجهة العرض ثلاثي الأبعاد (3D) فقط.`n`n• نعم (Yes): متابعة استخدام هذا الخط على مسؤوليتك.`n• لا (No): التبديل إلى Segoe UI (المُوصى به لتعريب كامل بدون أخطاء)."
    } else {
        "Font Compatibility Warning ($fontLabel):`n`nThis font may not work properly across all dialogs (such as AMS Settings and Send Print Job) and may cause text clipping or display issues. Native dialogs will fall back to Segoe UI while 3D/ImGui uses this font.`n`n• Yes: Keep using this font anyway.`n• No: Switch back to Segoe UI (Recommended for error-free full localization)."
    }
    $ans = [System.Windows.Forms.MessageBox]::Show($form, $warnMsg, "BambuStudio-Arabic", "YesNo", "Warning")
    if ($ans -eq "Yes") {
        $script:confirmedNonNativeFontKey = $key
        return $true
    }
    $script:confirmedNonNativeFontKey = ''
    $cmbFont.SelectedIndex = 0
    $lblCustomFontPath.Text = $cmbFont.SelectedItem.File
    Update-InstallerPreview
    return $false
}

$cmbFont.Add_SelectedIndexChanged({
    $sel = $cmbFont.SelectedItem
    $btnPickFont.Enabled = ($sel -and $sel.IsBrowse -and (-not $chkSafeNoDll.Checked))
    $lblCustomFontPath.Text = if ($sel -and $sel.IsBrowse) { $script:pickedCustomTtf } elseif ($sel) { $sel.File } else { "" }
})

$cmbFont.Add_SelectionChangeCommitted({
    $sel = $cmbFont.SelectedItem
    if ($sel -and -not $sel.NativeOk -and -not $sel.IsBrowse) {
        [void](Confirm-FontCompatibilityWarning)
    }
})

$btnPickFont.Add_Click({
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "TrueType Fonts (*.ttf)|*.ttf"
    $ofd.InitialDirectory = "$env:WINDIR\Fonts"
    if ($ofd.ShowDialog() -eq "OK") {
        $script:pickedCustomTtf = $ofd.FileName
        $lblCustomFontPath.Text = $ofd.FileName
        $script:confirmedNonNativeFontKey = ''
        Update-InstallerPreview
        [void](Confirm-FontCompatibilityWarning)
    }
})

$chkSetAr = New-Object System.Windows.Forms.CheckBox
$chkSetAr.Location = New-Object System.Drawing.Point(18, 146)
$chkSetAr.Size = New-Object System.Drawing.Size(565, 22)
$chkSetAr.Checked = $true
$grpPrefs.Controls.Add($chkSetAr)

$chkWebRtl = New-Object System.Windows.Forms.CheckBox
$chkWebRtl.Location = New-Object System.Drawing.Point(18, 170)
$chkWebRtl.Size = New-Object System.Drawing.Size(565, 22)
$chkWebRtl.Checked = $curIni.web_rtl
$grpPrefs.Controls.Add($chkWebRtl)

$chkBidi = New-Object System.Windows.Forms.CheckBox
$chkBidi.Location = New-Object System.Drawing.Point(18, 194)
$chkBidi.Size = New-Object System.Drawing.Size(565, 22)
$chkBidi.UseMnemonic = $false
$chkBidi.Checked = $curIni.bidi_shaping
$grpPrefs.Controls.Add($chkBidi)

$chkHms = New-Object System.Windows.Forms.CheckBox
$chkHms.Location = New-Object System.Drawing.Point(18, 218)
$chkHms.Size = New-Object System.Drawing.Size(565, 22)
$chkHms.Checked = $true
$grpPrefs.Controls.Add($chkHms)

$chkEnabled = New-Object System.Windows.Forms.CheckBox
$chkEnabled.Location = New-Object System.Drawing.Point(18, 242)
$chkEnabled.Size = New-Object System.Drawing.Size(565, 22)
$chkEnabled.Checked = $curIni.enabled
$grpPrefs.Controls.Add($chkEnabled)

$chkLog = New-Object System.Windows.Forms.CheckBox
$chkLog.Location = New-Object System.Drawing.Point(18, 266)
$chkLog.Size = New-Object System.Drawing.Size(565, 22)
$chkLog.Checked = $curIni.logging
$grpPrefs.Controls.Add($chkLog)

$chkSafeNoDll = New-Object System.Windows.Forms.CheckBox
$chkSafeNoDll.Location = New-Object System.Drawing.Point(18, 290)
$chkSafeNoDll.Size = New-Object System.Drawing.Size(565, 23)
$chkSafeNoDll.ForeColor = [System.Drawing.Color]::FromArgb(255, 214, 102)
$chkSafeNoDll.Checked = $curIni.safe_mode_nodll
$grpPrefs.Controls.Add($chkSafeNoDll)

$lblSacPreflight = New-Object System.Windows.Forms.Label
$lblSacPreflight.Location = New-Object System.Drawing.Point(18, 318)
$lblSacPreflight.Size = New-Object System.Drawing.Size(566, 36)
$lblSacPreflight.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
$lblSacPreflight.ForeColor = $fgMuted
$grpPrefs.Controls.Add($lblSacPreflight)

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.AutoPopDelay = 12000
$toolTip.InitialDelay = 350
$toolTip.ReshowDelay = 200

function Sync-SafeModeControlStates {
    $isFull = -not $chkSafeNoDll.Checked
    if ($script:installStatus -and -not $script:uiBusy -and -not $script:installProgress.Visible) {
        $script:installStatus.Text = if ($chkSafeNoDll.Checked) {
            if ($uiLang -eq 'ar') { 'الوضع الآمن: إعدادات الخط غير مفعّلة؛ يستخدم البرنامج خطوطه الأصلية.' } else { 'Safe Mode: font controls are inactive; Bambu uses its native fonts.' }
        } elseif ($uiLang -eq 'ar') { 'الوضع الكامل: الحجم يشمل نوافذ AMS والإرسال ونصوص 3D؛ أعد تشغيل البرنامج.' } else { 'Full Mode: font size covers native dialogs and 3D text; restart Bambu Studio.' }
    }
    $cmbFont.Enabled = $isFull
    $sel = $cmbFont.SelectedItem
    $btnPickFont.Enabled = ($isFull -and $sel -and $sel.IsBrowse)
    $cmbScale.Enabled = $isFull
    $chkBidi.Enabled = $isFull
    $chkEnabled.Enabled = $isFull
}

$script:TestedBambuVersions = @((Get-CompatibilityInfo).tested_versions)

$chkSafeNoDll.Add_Click({
    Sync-SafeModeControlStates
    if ($chkSafeNoDll.Checked) {
        $info = if ($uiLang -eq "ar") {
            "الوضع الآمن (بدون مكتبة dbgeng.dll):`n`n" +
            "• لا يضيف أي ملف DLL — يعمل مع تفعيل Smart App Control دون خطأ 0xc0e90002 ودون تعديل حماية ويندوز.`n" +
            "• يستخدم خانة اللغة التركية (Türkçe) مع حفظ نسخة احتياطية تلقائية لملفاتها الأصلية.`n" +
            "• ستظهر القوائم والتفضيلات والصفحة الرئيسية والأجهزة بالعربية، بينما تبقى نصوص العرض ثلاثي الأبعاد (3D) بالإنجليزية.`n" +
            "• ملاحظة: إعدادات خط وحجم العرض ثلاثي الأبعاد تنطبق فقط على التثبيت الكامل (وجود dbgeng.dll)."
        } else {
            "Safe Mode (No dbgeng.dll):`n`n" +
            "• Adds zero DLL files — runs cleanly with Windows 11 Smart App Control ON (no 0xc0e90002).`n" +
            "• Uses the Türkçe language slot (with automatic backups of original Turkish files).`n" +
            "• Menus, dialogs, Home, and Device pages appear in Arabic; 3D viewport overlays stay in English.`n" +
            "• Note: 3D font, scale, and BiDi options only apply in Full Mode (with dbgeng.dll)."
        }
        [System.Windows.Forms.MessageBox]::Show($info, "Safe Mode (No DLL)", "OK", "Information") | Out-Null
    }
    Refresh-Status
})

# --- TAB 2: 3D Printing Keywords Customizer ---
$lblKwHint = New-Object System.Windows.Forms.Label
$lblKwHint.Location = New-Object System.Drawing.Point(12, 6)
$lblKwHint.Size = New-Object System.Drawing.Size(608, 22)
$lblKwHint.ForeColor = $fgMuted
$lblKwHint.UseMnemonic = $false
$tabKeywords.Controls.Add($lblKwHint)

$btnKwPresetPhonetic = New-Object System.Windows.Forms.Button
$btnKwPresetPhonetic.Location = New-Object System.Drawing.Point(12, 32)
$btnKwPresetPhonetic.Size = New-Object System.Drawing.Size(156, 28)
$btnKwPresetPhonetic.FlatStyle = "Flat"
$btnKwPresetPhonetic.BackColor = [System.Drawing.Color]::FromArgb(30, 96, 56)
$btnKwPresetPhonetic.ForeColor = [System.Drawing.Color]::White
$tabKeywords.Controls.Add($btnKwPresetPhonetic)

$btnKwPresetEnglish = New-Object System.Windows.Forms.Button
$btnKwPresetEnglish.Location = New-Object System.Drawing.Point(174, 32)
$btnKwPresetEnglish.Size = New-Object System.Drawing.Size(120, 28)
$btnKwPresetEnglish.FlatStyle = "Flat"
$btnKwPresetEnglish.BackColor = $btnGray
$btnKwPresetEnglish.ForeColor = $fgText
$tabKeywords.Controls.Add($btnKwPresetEnglish)

$btnKwReset = New-Object System.Windows.Forms.Button
$btnKwReset.Location = New-Object System.Drawing.Point(300, 32)
$btnKwReset.Size = New-Object System.Drawing.Size(124, 28)
$btnKwReset.FlatStyle = "Flat"
$btnKwReset.BackColor = $btnGray
$btnKwReset.ForeColor = $fgText
$tabKeywords.Controls.Add($btnKwReset)

$lblKwSearch = New-Object System.Windows.Forms.Label
$lblKwSearch.Location = New-Object System.Drawing.Point(430, 36)
$lblKwSearch.Size = New-Object System.Drawing.Size(44, 20)
$lblKwSearch.ForeColor = $fgMuted
$lblKwSearch.TextAlign = "MiddleRight"
$tabKeywords.Controls.Add($lblKwSearch)

$txtKwSearch = New-Object System.Windows.Forms.TextBox
$txtKwSearch.Location = New-Object System.Drawing.Point(478, 33)
$txtKwSearch.Size = New-Object System.Drawing.Size(142, 25)
$txtKwSearch.BackColor = $cardBg
$txtKwSearch.ForeColor = $fgText
$tabKeywords.Controls.Add($txtKwSearch)

$lblKwColTerm = New-Object System.Windows.Forms.Label
$lblKwColTerm.Location = New-Object System.Drawing.Point(14, 66)
$lblKwColTerm.Size = New-Object System.Drawing.Size(262, 18)
$lblKwColTerm.ForeColor = $fgMuted
$lblKwColTerm.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$tabKeywords.Controls.Add($lblKwColTerm)

$lblKwColChoice = New-Object System.Windows.Forms.Label
$lblKwColChoice.Location = New-Object System.Drawing.Point(284, 66)
$lblKwColChoice.Size = New-Object System.Drawing.Size(330, 18)
$lblKwColChoice.ForeColor = $fgMuted
$lblKwColChoice.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$tabKeywords.Controls.Add($lblKwColChoice)

$pnlKwList = New-Object System.Windows.Forms.Panel
$pnlKwList.Location = New-Object System.Drawing.Point(10, 86)
$pnlKwList.Size = New-Object System.Drawing.Size(612, 442)
$pnlKwList.BackColor = $cardBg
$pnlKwList.BorderStyle = "FixedSingle"
$pnlKwList.AutoScroll = $true
$tabKeywords.Controls.Add($pnlKwList)

$script:kwRowCtrls = @()
if ($glossaryData -and $glossaryData.keywords) {
    $yPos = 0
    $rowIdx = 0
    foreach ($kw in $glossaryData.keywords) {
        $rowPanel = New-Object System.Windows.Forms.Panel
        $rowPanel.Location = New-Object System.Drawing.Point(0, $yPos)
        $rowPanel.Size = New-Object System.Drawing.Size(590, 62)
        $rowPanel.BackColor = if (($rowIdx % 2) -eq 0) { $cardBg } else { $rowAltBg }
        $pnlKwList.Controls.Add($rowPanel)

        $lblTerm = New-Object System.Windows.Forms.Label
        $lblTerm.Location = New-Object System.Drawing.Point(10, 6)
        $lblTerm.Size = New-Object System.Drawing.Size(260, 22)
        $lblTerm.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
        $lblTerm.ForeColor = $fgText
        $lblTerm.UseMnemonic = $false
        $lblTerm.Text = "$($kw.en)  —  $($kw.ar)"
        $rowPanel.Controls.Add($lblTerm)

        $lblDesc = New-Object System.Windows.Forms.Label
        $lblDesc.Location = New-Object System.Drawing.Point(10, 31)
        $lblDesc.Size = New-Object System.Drawing.Size(260, 26)
        $lblDesc.Font = New-Object System.Drawing.Font("Segoe UI", 8)
        $lblDesc.ForeColor = $fgMuted
        $lblDesc.UseMnemonic = $false
        $rowPanel.Controls.Add($lblDesc)

        $cmbOpt = New-Object System.Windows.Forms.ComboBox
        $cmbOpt.Location = New-Object System.Drawing.Point(276, 5)
        $cmbOpt.Size = New-Object System.Drawing.Size(304, 25)
        $cmbOpt.DropDownStyle = "DropDownList"
        $cmbOpt.BackColor = $bgDark
        $cmbOpt.ForeColor = $fgText
        $rowPanel.Controls.Add($cmbOpt)

        $txtCustom = New-Object System.Windows.Forms.TextBox
        $txtCustom.Location = New-Object System.Drawing.Point(276, 33)
        $txtCustom.Size = New-Object System.Drawing.Size(304, 23)
        $txtCustom.BackColor = $inputRoBg
        $txtCustom.ForeColor = $fgMuted
        $txtCustom.ReadOnly = $true
        $rowPanel.Controls.Add($txtCustom)

        $savedChoice = if ($curKwChoices.ContainsKey($kw.id)) { $curKwChoices[$kw.id] } else { @{ option = "default"; custom = "" } }
        $meta = @{
            kw        = $kw
            rowPanel  = $rowPanel
            lblDesc   = $lblDesc
            cmb       = $cmbOpt
            txtCustom = $txtCustom
        }
        $cmbOpt.Tag = $meta

        $cmbOpt.Add_SelectedIndexChanged({
            param($sender, $e)
            $m = $sender.Tag
            $optCount = $m.kw.options.Count
            if ($sender.SelectedIndex -ge $optCount) {
                $m.txtCustom.ReadOnly = $false
                $m.txtCustom.BackColor = $bgDark
                $m.txtCustom.ForeColor = $fgText
                if (-not $m.txtCustom.Text -or $m.txtCustom.Text.Contains(" | ")) {
                    $m.txtCustom.Text = "$($m.kw.options[0].sg) / $($m.kw.options[0].pl)"
                }
            } elseif ($sender.SelectedIndex -ge 0) {
                $opt = $m.kw.options[$sender.SelectedIndex]
                $m.txtCustom.ReadOnly = $true
                $m.txtCustom.BackColor = $inputRoBg
                $m.txtCustom.ForeColor = $fgMuted
                $m.txtCustom.Text = "$($opt.sg) / $($opt.pl)"
            }
        })

        if ($savedChoice.option -eq "custom") {
            $txtCustom.Text = $savedChoice.custom
        }

        $script:kwRowCtrls += @{
            meta        = $meta
            initOption  = $savedChoice.option
            initCustom  = $savedChoice.custom
        }

        $yPos += 62
        $rowIdx++
    }
}

function Apply-KeywordPreset {
    param([string]$TargetOptionId)
    foreach ($entry in $script:kwRowCtrls) {
        $kw = $entry.meta.kw
        $idx = 0
        for ($i = 0; $i -lt $kw.options.Count; $i++) {
            if ($kw.options[$i].id -eq $TargetOptionId) { $idx = $i; break }
        }
        $entry.initOption = $kw.options[$idx].id
        $entry.initCustom = ""
        $entry.meta.cmb.SelectedIndex = $idx
    }
}

function Filter-KeywordRows {
    param([string]$Query)
    $q = if ($Query) { $Query.Trim().ToLowerInvariant() } else { "" }
    $pnlKwList.SuspendLayout()
    $pnlKwList.AutoScrollPosition = New-Object System.Drawing.Point(0, 0)
    $y = 0
    $visIdx = 0
    foreach ($entry in $script:kwRowCtrls) {
        $m = $entry.meta
        $kw = $m.kw
        $hay = "$($kw.id) $($kw.en) $($kw.ar) $($kw.desc_en) $($kw.desc_ar)".ToLowerInvariant()
        $show = (-not $q -or $hay.Contains($q))
        $m.rowPanel.Visible = $show
        if ($show) {
            $m.rowPanel.Location = New-Object System.Drawing.Point(0, $y)
            $m.rowPanel.BackColor = if (($visIdx % 2) -eq 0) { $cardBg } else { $rowAltBg }
            $y += 62
            $visIdx++
        }
    }
    $pnlKwList.ResumeLayout()
}

$txtKwSearch.Add_TextChanged({
    Filter-KeywordRows $txtKwSearch.Text
})

function Populate-KeywordDropdowns {
    foreach ($entry in $script:kwRowCtrls) {
        $m = $entry.meta
        $kw = $m.kw
        $curSelOptId = $entry.initOption
        if ($m.cmb.Items.Count -gt 0) {
            if ($m.cmb.SelectedIndex -ge $kw.options.Count) {
                $curSelOptId = "custom"
            } elseif ($m.cmb.SelectedIndex -ge 0) {
                $curSelOptId = $kw.options[$m.cmb.SelectedIndex].id
            }
        }

        $m.cmb.BeginUpdate()
        $m.cmb.Items.Clear()
        $targetIdx = 0
        $i = 0
        foreach ($o in $kw.options) {
            $lbl = if ($uiLang -eq "ar") { $o.label_ar } else { $o.label_en }
            [void]$m.cmb.Items.Add($lbl)
            if ($o.id -eq $curSelOptId) { $targetIdx = $i }
            $i++
        }
        $custLbl = if ($uiLang -eq "ar") { "مخصص (اكتب مصطلحك أدناه)..." } else { "Custom (type your own below)..." }
        [void]$m.cmb.Items.Add($custLbl)
        if ($curSelOptId -eq "custom") { $targetIdx = $kw.options.Count }
        $m.cmb.SelectedIndex = $targetIdx
        $m.cmb.EndUpdate()

        $m.lblDesc.Text = if ($uiLang -eq "ar") { $kw.desc_ar } else { $kw.desc_en }
        $m.lblDesc.RightToLeft = if ($uiLang -eq "ar") { [System.Windows.Forms.RightToLeft]::Yes } else { [System.Windows.Forms.RightToLeft]::No }
        if ($curSelOptId -eq "custom" -and $entry.initCustom) {
            $m.txtCustom.Text = $entry.initCustom
            $m.txtCustom.ReadOnly = $false
            $m.txtCustom.BackColor = $bgDark
            $m.txtCustom.ForeColor = $fgText
        }
    }
}

function Get-GuiKeywordChoices {
    $choices = @{}
    foreach ($entry in $script:kwRowCtrls) {
        $m = $entry.meta
        $kw = $m.kw
        $idx = $m.cmb.SelectedIndex
        if ($idx -ge $kw.options.Count) {
            $cust = $m.txtCustom.Text.Trim()
            $choices[$kw.id] = @{ option = "custom"; custom = $cust }
        } elseif ($idx -ge 0) {
            $choices[$kw.id] = @{ option = $kw.options[$idx].id; custom = "" }
        } else {
            $choices[$kw.id] = @{ option = "default"; custom = "" }
        }
    }
    return $choices
}

$btnKwPresetPhonetic.Add_Click({ Apply-KeywordPreset "phonetic" })
$btnKwPresetEnglish.Add_Click({ Apply-KeywordPreset "english" })
$btnKwReset.Add_Click({ Apply-KeywordPreset "default" })

# --- TAB 3: Offline Arabic 3D Text Helper (for Safe Mode / No-RTL apps) ---
$script:ArabicFormsTable = @{
    0x0621 = @(0xFE80, 0, 0, 0)
    0x0622 = @(0xFE81, 0xFE82, 0, 0)
    0x0623 = @(0xFE83, 0xFE84, 0, 0)
    0x0624 = @(0xFE85, 0xFE86, 0, 0)
    0x0625 = @(0xFE87, 0xFE88, 0, 0)
    0x0626 = @(0xFE89, 0xFE8A, 0xFE8B, 0xFE8C)
    0x0627 = @(0xFE8D, 0xFE8E, 0, 0)
    0x0628 = @(0xFE8F, 0xFE90, 0xFE91, 0xFE92)
    0x0629 = @(0xFE93, 0xFE94, 0, 0)
    0x062A = @(0xFE95, 0xFE96, 0xFE97, 0xFE98)
    0x062B = @(0xFE99, 0xFE9A, 0xFE9B, 0xFE9C)
    0x062C = @(0xFE9D, 0xFE9E, 0xFE9F, 0xFEA0)
    0x062D = @(0xFEA1, 0xFEA2, 0xFEA3, 0xFEA4)
    0x062E = @(0xFEA5, 0xFEA6, 0xFEA7, 0xFEA8)
    0x062F = @(0xFEA9, 0xFEAA, 0, 0)
    0x0630 = @(0xFEAB, 0xFEAC, 0, 0)
    0x0631 = @(0xFEAD, 0xFEAE, 0, 0)
    0x0632 = @(0xFEAF, 0xFEB0, 0, 0)
    0x0633 = @(0xFEB1, 0xFEB2, 0xFEB3, 0xFEB4)
    0x0634 = @(0xFEB5, 0xFEB6, 0xFEB7, 0xFEB8)
    0x0635 = @(0xFEB9, 0xFEBA, 0xFEBB, 0xFEBC)
    0x0636 = @(0xFEBD, 0xFEBE, 0xFEBF, 0xFEC0)
    0x0637 = @(0xFEC1, 0xFEC2, 0xFEC3, 0xFEC4)
    0x0638 = @(0xFEC5, 0xFEC6, 0xFEC7, 0xFEC8)
    0x0639 = @(0xFEC9, 0xFECA, 0xFECB, 0xFECC)
    0x063A = @(0xFECD, 0xFECE, 0xFECF, 0xFED0)
    0x0640 = @(0x0640, 0x0640, 0x0640, 0x0640)
    0x0641 = @(0xFED1, 0xFED2, 0xFED3, 0xFED4)
    0x0642 = @(0xFED5, 0xFED6, 0xFED7, 0xFED8)
    0x0643 = @(0xFED9, 0xFEDA, 0xFEDB, 0xFEDC)
    0x0644 = @(0xFEDD, 0xFEDE, 0xFEDF, 0xFEE0)
    0x0645 = @(0xFEE1, 0xFEE2, 0xFEE3, 0xFEE4)
    0x0646 = @(0xFEE5, 0xFEE6, 0xFEE7, 0xFEE8)
    0x0647 = @(0xFEE9, 0xFEEA, 0xFEEB, 0xFEEC)
    0x0648 = @(0xFEED, 0xFEEE, 0, 0)
    0x0649 = @(0xFEEF, 0xFEF0, 0, 0)
    0x064A = @(0xFEF1, 0xFEF2, 0xFEF3, 0xFEF4)
    0x0671 = @(0xFB50, 0xFB51, 0, 0)
    0x067E = @(0xFB56, 0xFB57, 0xFB58, 0xFB59)
    0x0686 = @(0xFB7A, 0xFB7B, 0xFB7C, 0xFB7D)
    0x0698 = @(0xFB8A, 0xFB8B, 0, 0)
    0x06A9 = @(0xFB8E, 0xFB8F, 0xFB90, 0xFB91)
    0x06AF = @(0xFB92, 0xFB93, 0xFB94, 0xFB95)
    0x06CC = @(0xFBFC, 0xFBFD, 0xFBFE, 0xFBFF)
}

function Test-ArabicTransparentMark {
    param([int]$Cp)
    return (($Cp -ge 0x064B -and $Cp -le 0x065F) -or $Cp -eq 0x0670 -or ($Cp -ge 0x06D6 -and $Cp -le 0x06ED) -or ($Cp -ge 0x0610 -and $Cp -le 0x061A))
}

function Get-ArabicBidiType {
    param([int]$Cp)
    if ($Cp -eq 0x200E) { return 'L' }
    if ($Cp -eq 0x200F) { return 'R' }
    if ($Cp -ge 0x0660 -and $Cp -le 0x0669) { return 'AN' }
    if ($Cp -ge 0x06F0 -and $Cp -le 0x06F9) { return 'EN' }
    if (($Cp -ge 0x0600 -and $Cp -le 0x06FF) -or ($Cp -ge 0x0750 -and $Cp -le 0x077F) -or ($Cp -ge 0x08A0 -and $Cp -le 0x08FF) -or ($Cp -ge 0xFB50 -and $Cp -le 0xFDFF) -or ($Cp -ge 0xFE70 -and $Cp -le 0xFEFF)) {
        if ($Cp -eq 0x060C -or $Cp -eq 0x061B -or $Cp -eq 0x061F) { return 'ON' }
        return 'AL'
    }
    if ($Cp -ge 48 -and $Cp -le 57) { return 'EN' }
    if ($Cp -eq 43 -or $Cp -eq 45) { return 'ES' }
    if ($Cp -eq 37 -or $Cp -eq 36 -or $Cp -eq 0x00B0 -or $Cp -eq 35) { return 'ET' }
    if ($Cp -eq 46 -or $Cp -eq 44 -or $Cp -eq 58 -or $Cp -eq 47) { return 'CS' }
    if ($Cp -eq 32 -or $Cp -eq 9) { return 'WS' }
    if (($Cp -ge 65 -and $Cp -le 90) -or ($Cp -ge 97 -and $Cp -le 122) -or ($Cp -ge 0x00C0 -and $Cp -le 0x02AF) -or ($Cp -ge 0x0370 -and $Cp -le 0x052F)) { return 'L' }
    return 'ON'
}

function ConvertTo-ShapedArabicLine {
    param([string]$Line, [bool]$JoinLetters = $true, [bool]$ReverseVisual = $true, [bool]$StripMarks = $false)
    if ([string]::IsNullOrEmpty($Line)) { return '' }
    $cps = [int[]]($Line.ToCharArray() | ForEach-Object { [int]$_ })
    $hasArabic = $false
    foreach ($cp in $cps) {
        if ((Get-ArabicBidiType $cp) -eq 'AL') { $hasArabic = $true; break }
    }
    if (-not $hasArabic) { return $Line }

    # Step 1: Build shaped clusters (keeping trailing marks bound to their base glyph if preserved)
    $clusters = [Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $cps.Count; $i++) {
        $cp = $cps[$i]
        if (Test-ArabicTransparentMark $cp) {
            if (-not $StripMarks -and $clusters.Count -gt 0) {
                $clusters[$clusters.Count - 1].Text += [char]$cp
            }
            continue
        }
        if ($cp -eq 0x200C -or $cp -eq 0x200D) { continue }

        $outCp = $cp
        $bidi = Get-ArabicBidiType $cp
        if ($JoinLetters) {
            $prevIdx = -1
            for ($j = $i - 1; $j -ge 0; $j--) { if (-not (Test-ArabicTransparentMark $cps[$j])) { $prevIdx = $j; break } }
            $nextIdx = -1
            for ($j = $i + 1; $j -lt $cps.Count; $j++) { if (-not (Test-ArabicTransparentMark $cps[$j])) { $nextIdx = $j; break } }
            $prevJ = ($prevIdx -ge 0) -and ($cps[$prevIdx] -eq 0x200D -or ($script:ArabicFormsTable.ContainsKey($cps[$prevIdx]) -and $script:ArabicFormsTable[$cps[$prevIdx]][2] -ne 0))
            $nextJ = ($nextIdx -ge 0) -and ($cps[$nextIdx] -eq 0x200D -or ($script:ArabicFormsTable.ContainsKey($cps[$nextIdx]) -and $script:ArabicFormsTable[$cps[$nextIdx]][1] -ne 0))

            $lig = 0
            if ($cp -eq 0x0644 -and $nextIdx -ge 0) {
                switch ($cps[$nextIdx]) {
                    0x0622 { $lig = if ($prevJ) { 0xFEF6 } else { 0xFEF5 } }
                    0x0623 { $lig = if ($prevJ) { 0xFEF8 } else { 0xFEF7 } }
                    0x0625 { $lig = if ($prevJ) { 0xFEFA } else { 0xFEF9 } }
                    0x0627 { $lig = if ($prevJ) { 0xFEFC } else { 0xFEFB } }
                }
            }
            if ($lig -ne 0) {
                $clusterText = [string][char]$lig
                if (-not $StripMarks) {
                    for ($m = $i + 1; $m -lt $nextIdx; $m++) { $clusterText += [char]$cps[$m] }
                }
                $clusters.Add([pscustomobject]@{ Cp = $lig; Text = $clusterText; Type = 'AL'; Level = 0 })
                $i = $nextIdx
                continue
            }
            if ($script:ArabicFormsTable.ContainsKey($cp)) {
                $f = $script:ArabicFormsTable[$cp]
                if ($prevJ -and $nextJ -and $f[3] -ne 0) { $outCp = $f[3] }
                elseif ($prevJ -and $f[1] -ne 0) { $outCp = $f[1] }
                elseif ($nextJ -and $f[2] -ne 0) { $outCp = $f[2] }
                else { $outCp = $f[0] }
                $bidi = 'AL'
            }
        }
        $clusters.Add([pscustomobject]@{ Cp = $outCp; Text = ([string][char]$outCp); Type = $bidi; Level = 0 })
    }
    if ($clusters.Count -eq 0) { return '' }
    if (-not $ReverseVisual) {
        return (($clusters | ForEach-Object { $_.Text }) -join '')
    }

    # Step 2: Visual BiDi reordering (UAX #9 subset matching arabic_shaper.cpp)
    $baseLevel = 1
    foreach ($it in $clusters) {
        if ($it.Type -eq 'L') { $baseLevel = 0; break }
        if ($it.Type -eq 'AL' -or $it.Type -eq 'R') { $baseLevel = 1; break }
    }
    $lastStrong = if ($baseLevel -eq 1) { 'AL' } else { 'L' }
    for ($i = 0; $i -lt $clusters.Count; $i++) {
        $t = $clusters[$i].Type
        if ($t -eq 'L' -or $t -eq 'R' -or $t -eq 'AL') {
            $lastStrong = $t
            if ($t -eq 'AL') { $clusters[$i].Type = 'R' }
        } elseif ($t -eq 'EN') {
            if ($lastStrong -eq 'L') { $clusters[$i].Type = 'L'; continue }
            $j = $i
            while ($j -lt $clusters.Count -and $clusters[$j].Type -eq 'EN') { $j++ }
            $followedL = ($j -lt $clusters.Count -and $clusters[$j].Type -eq 'L')
            $prevDotExt = ($i -gt 0 -and $clusters[$i - 1].Cp -eq 46 -and ($i -eq 1 -or $clusters[$i - 2].Type -in @('WS','ON')))
            if ($followedL -and $prevDotExt) {
                $clusters[$i - 1].Type = 'L'
                for ($k = $i; $k -lt $j; $k++) { $clusters[$k].Type = 'L' }
                $lastStrong = 'L'; $i = $j - 1
            }
        }
    }
    for ($i = 0; $i + 1 -lt $clusters.Count; $i++) {
        if ($clusters[$i].Cp -eq 47 -and ($i -eq 0 -or $clusters[$i - 1].Type -in @('WS','ON')) -and $clusters[$i + 1].Type -in @('L','EN')) {
            $clusters[$i].Type = 'L'
        }
    }
    for ($i = 0; $i -lt $clusters.Count; $i++) {
        if ($clusters[$i].Type -in @('CS','ES')) {
            $resolvedPair = $false
            if ($i -gt 0 -and $i + 1 -lt $clusters.Count) {
                $pt = $clusters[$i - 1].Type; $nt = $clusters[$i + 1].Type
                if ($pt -eq 'EN' -and $nt -eq 'EN') { $clusters[$i].Type = 'EN'; $resolvedPair = $true }
                elseif ($pt -eq 'AN' -and $nt -eq 'AN' -and $clusters[$i].Type -eq 'CS') { $clusters[$i].Type = 'AN'; $resolvedPair = $true }
            }
            if (-not $resolvedPair -and $clusters[$i].Type -eq 'ES' -and $i + 1 -lt $clusters.Count -and $clusters[$i + 1].Type -eq 'EN') {
                if ($i -eq 0 -or $clusters[$i - 1].Type -in @('WS','ON','CS')) { $clusters[$i].Type = 'EN' }
            }
        }
    }
    for ($i = 0; $i -lt $clusters.Count; $i++) {
        if ($clusters[$i].Type -eq 'ET') {
            $adjEn = ($i -gt 0 -and $clusters[$i - 1].Type -eq 'EN') -or ($i + 1 -lt $clusters.Count -and $clusters[$i + 1].Type -eq 'EN')
            if ($adjEn) { $clusters[$i].Type = 'EN' }
        }
    }
    for ($i = 0; $i -lt $clusters.Count; $i++) {
        if ($clusters[$i].Type -in @('L','R','EN','AN')) { continue }
        $j = $i
        while ($j -lt $clusters.Count -and $clusters[$j].Type -notin @('L','R','EN','AN')) { $j++ }
        $lt = if ($i -gt 0) { $clusters[$i - 1].Type } elseif ($baseLevel) { 'R' } else { 'L' }
        $rt = if ($j -lt $clusters.Count) { $clusters[$j].Type } elseif ($baseLevel) { 'R' } else { 'L' }
        $ln = if ($lt -eq 'L') { 'L' } else { 'R' }
        $rn = if ($rt -eq 'L') { 'L' } else { 'R' }
        $resT = if ($ln -eq $rn) { $ln } elseif ($baseLevel) { 'R' } else { 'L' }
        for ($k = $i; $k -lt $j; $k++) { $clusters[$k].Type = $resT }
        $i = $j - 1
    }
    $maxLvl = $baseLevel
    $mirrorMap = @{ 40 = 41; 41 = 40; 91 = 93; 93 = 91; 123 = 125; 125 = 123; 60 = 62; 62 = 60; 0x00AB = 0x00BB; 0x00BB = 0x00AB }
    for ($i = 0; $i -lt $clusters.Count; $i++) {
        $t = $clusters[$i].Type
        if (($baseLevel -band 1) -eq 0) {
            if ($t -eq 'R') { $clusters[$i].Level = $baseLevel + 1 }
            elseif ($t -in @('AN','EN')) { $clusters[$i].Level = $baseLevel + 2 }
            else { $clusters[$i].Level = $baseLevel }
        } else {
            if ($t -in @('L','EN','AN')) { $clusters[$i].Level = $baseLevel + 1 }
            else { $clusters[$i].Level = $baseLevel }
        }
        if ($clusters[$i].Level -gt $maxLvl) { $maxLvl = $clusters[$i].Level }
        if (($clusters[$i].Level -band 1) -and $mirrorMap.ContainsKey($clusters[$i].Cp)) {
            $mc = [char]$mirrorMap[$clusters[$i].Cp]
            $clusters[$i].Cp = [int]$mc; $clusters[$i].Text = [string]$mc
        }
    }
    for ($lvl = $maxLvl; $lvl -ge 1; $lvl--) {
        $i = 0
        while ($i -lt $clusters.Count) {
            if ($clusters[$i].Level -ge $lvl) {
                $j = $i + 1
                while ($j -lt $clusters.Count -and $clusters[$j].Level -ge $lvl) { $j++ }
                $len = $j - $i
                for ($a = 0; $a -lt [Math]::Floor($len / 2); $a++) {
                    $tmp = $clusters[$i + $a]
                    $clusters[$i + $a] = $clusters[$j - 1 - $a]
                    $clusters[$j - 1 - $a] = $tmp
                }
                $i = $j
            } else { $i++ }
        }
    }
    return (($clusters | ForEach-Object { $_.Text }) -join '')
}

function ConvertTo-ShapedArabicText {
    param([string]$Text, [bool]$JoinLetters = $true, [bool]$ReverseVisual = $true, [bool]$StripMarks = $false)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $lines = $Text -split "`r?`n", -1
    $out = foreach ($ln in $lines) {
        ConvertTo-ShapedArabicLine -Line $ln -JoinLetters $JoinLetters -ReverseVisual $ReverseVisual -StripMarks $StripMarks
    }
    return ($out -join "`r`n")
}

$lblHelperIntro = New-Object System.Windows.Forms.Label
$lblHelperIntro.Location = New-Object System.Drawing.Point(12, 10)
$lblHelperIntro.Size = New-Object System.Drawing.Size(606, 52)
$lblHelperIntro.ForeColor = $fgMuted
$lblHelperIntro.UseMnemonic = $false
$tabTextHelper.Controls.Add($lblHelperIntro)

$lblHelperIn = New-Object System.Windows.Forms.Label
$lblHelperIn.Location = New-Object System.Drawing.Point(12, 66)
$lblHelperIn.Size = New-Object System.Drawing.Size(606, 20)
$lblHelperIn.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$tabTextHelper.Controls.Add($lblHelperIn)

$txtHelperIn = New-Object System.Windows.Forms.TextBox
$txtHelperIn.Location = New-Object System.Drawing.Point(12, 90)
$txtHelperIn.Size = New-Object System.Drawing.Size(606, 86)
$txtHelperIn.Multiline = $true
$txtHelperIn.ScrollBars = 'Vertical'
$txtHelperIn.BackColor = $cardBg
$txtHelperIn.ForeColor = $fgText
$txtHelperIn.Font = New-Object System.Drawing.Font('Segoe UI', 12)
$txtHelperIn.RightToLeft = 'Yes'
$txtHelperIn.Text = 'برنامج بامبو لاب'
$tabTextHelper.Controls.Add($txtHelperIn)

$chkHelperJoin = New-Object System.Windows.Forms.CheckBox
$chkHelperJoin.Location = New-Object System.Drawing.Point(14, 184)
$chkHelperJoin.Size = New-Object System.Drawing.Size(604, 22)
$chkHelperJoin.Checked = $true
$tabTextHelper.Controls.Add($chkHelperJoin)

$chkHelperReverse = New-Object System.Windows.Forms.CheckBox
$chkHelperReverse.Location = New-Object System.Drawing.Point(14, 208)
$chkHelperReverse.Size = New-Object System.Drawing.Size(604, 22)
$chkHelperReverse.Checked = $true
$tabTextHelper.Controls.Add($chkHelperReverse)

$chkHelperStripMarks = New-Object System.Windows.Forms.CheckBox
$chkHelperStripMarks.Location = New-Object System.Drawing.Point(14, 232)
$chkHelperStripMarks.Size = New-Object System.Drawing.Size(604, 22)
$chkHelperStripMarks.Checked = $false
$tabTextHelper.Controls.Add($chkHelperStripMarks)

$btnHelperSample1 = New-Object System.Windows.Forms.Button
$btnHelperSample1.Location = New-Object System.Drawing.Point(12, 260)
$btnHelperSample1.Size = New-Object System.Drawing.Size(156, 28)
$btnHelperSample1.FlatStyle = 'Flat'
$btnHelperSample1.BackColor = $btnGray
$btnHelperSample1.Text = 'برنامج بامبو لاب'
$tabTextHelper.Controls.Add($btnHelperSample1)

$btnHelperSample2 = New-Object System.Windows.Forms.Button
$btnHelperSample2.Location = New-Object System.Drawing.Point(174, 260)
$btnHelperSample2.Size = New-Object System.Drawing.Size(156, 28)
$btnHelperSample2.FlatStyle = 'Flat'
$btnHelperSample2.BackColor = $btnGray
$btnHelperSample2.Text = 'PLA 1 — طباعة'
$tabTextHelper.Controls.Add($btnHelperSample2)

$btnHelperClear = New-Object System.Windows.Forms.Button
$btnHelperClear.Location = New-Object System.Drawing.Point(336, 260)
$btnHelperClear.Size = New-Object System.Drawing.Size(96, 28)
$btnHelperClear.FlatStyle = 'Flat'
$btnHelperClear.BackColor = $btnGray
$tabTextHelper.Controls.Add($btnHelperClear)

$lblHelperOut = New-Object System.Windows.Forms.Label
$lblHelperOut.Location = New-Object System.Drawing.Point(12, 296)
$lblHelperOut.Size = New-Object System.Drawing.Size(606, 20)
$lblHelperOut.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$tabTextHelper.Controls.Add($lblHelperOut)

$txtHelperOut = New-Object System.Windows.Forms.TextBox
$txtHelperOut.Location = New-Object System.Drawing.Point(12, 320)
$txtHelperOut.Size = New-Object System.Drawing.Size(606, 86)
$txtHelperOut.Multiline = $true
$txtHelperOut.ReadOnly = $true
$txtHelperOut.ScrollBars = 'Vertical'
$txtHelperOut.BackColor = $inputRoBg
$txtHelperOut.ForeColor = [System.Drawing.Color]::FromArgb(130, 224, 170)
$txtHelperOut.Font = New-Object System.Drawing.Font('Segoe UI', 12)
$txtHelperOut.RightToLeft = 'No'
$tabTextHelper.Controls.Add($txtHelperOut)

$btnHelperCopy = New-Object System.Windows.Forms.Button
$btnHelperCopy.Location = New-Object System.Drawing.Point(12, 416)
$btnHelperCopy.Size = New-Object System.Drawing.Size(268, 34)
$btnHelperCopy.FlatStyle = 'Flat'
$btnHelperCopy.BackColor = $accent
$btnHelperCopy.ForeColor = [System.Drawing.Color]::White
$btnHelperCopy.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
$tabTextHelper.Controls.Add($btnHelperCopy)

$lblHelperCopyState = New-Object System.Windows.Forms.Label
$lblHelperCopyState.Location = New-Object System.Drawing.Point(290, 422)
$lblHelperCopyState.Size = New-Object System.Drawing.Size(326, 22)
$lblHelperCopyState.ForeColor = $accent
$tabTextHelper.Controls.Add($lblHelperCopyState)

function Update-ArabicTextHelper {
    $txtHelperOut.Text = ConvertTo-ShapedArabicText -Text $txtHelperIn.Text `
        -JoinLetters $chkHelperJoin.Checked -ReverseVisual $chkHelperReverse.Checked -StripMarks $chkHelperStripMarks.Checked
    $lblHelperCopyState.Text = ''
}

$txtHelperIn.Add_TextChanged({ Update-ArabicTextHelper })
$chkHelperJoin.Add_Click({ Update-ArabicTextHelper })
$chkHelperReverse.Add_Click({ Update-ArabicTextHelper })
$chkHelperStripMarks.Add_Click({ Update-ArabicTextHelper })
$btnHelperSample1.Add_Click({ $txtHelperIn.Text = 'برنامج بامبو لاب' })
$btnHelperSample2.Add_Click({ $txtHelperIn.Text = 'PLA 1 — طباعة' })
$btnHelperClear.Add_Click({ $txtHelperIn.Text = '' })
$btnHelperCopy.Add_Click({
    Update-ArabicTextHelper
    if ($txtHelperOut.Text) {
        try {
            [Windows.Forms.Clipboard]::SetText($txtHelperOut.Text)
            $lblHelperCopyState.Text = if ($uiLang -eq 'ar') { 'تم نسخ النص المُشكَّل — ألصقه في أداة النص ثلاثي الأبعاد.' } else { 'Shaped text copied — paste into 3D Text Tool.' }
        } catch {
            $lblHelperCopyState.Text = if ($uiLang -eq 'ar') { 'تعذر الوصول للحافظة؛ انسخ النص يدوياً من المربع.' } else { 'Clipboard unavailable; select and copy manually.' }
        }
    }
})
Update-ArabicTextHelper

# --- TAB 3: Font / terminology preview and privacy-conscious diagnostics ---
. (Join-Path $Root 'Diagnostics.ps1')
$tabPreview = New-Object System.Windows.Forms.TabPage
$tabPreview.Text = 'معاينة وتشخيص'
$tabPreview.BackColor = $bgDark; $tabPreview.ForeColor = $fgText
# Preview/diagnostics is temporarily hidden; keep its implementation for later.
$previewHint = New-Object System.Windows.Forms.Label
$previewHint.SetBounds(12, 8, 596, 34)
$previewHint.Text = 'معاينة خط ويندوز والمصطلحات قبل التثبيت. اختبر العرض ثلاثي الأبعاد داخل Bambu Studio. / Windows font preview; final 3D rendering needs Bambu Studio.'
$tabPreview.Controls.Add($previewHint)
$previewBox = New-Object System.Windows.Forms.Label
$previewBox.SetBounds(12, 48, 596, 172)
$previewBox.BackColor = $cardBg; $previewBox.ForeColor = $fgText
$previewBox.BorderStyle = 'FixedSingle'; $previewBox.UseCompatibleTextRendering = $true
$previewBox.UseMnemonic = $false; $previewBox.Padding = [Windows.Forms.Padding]::new(10)
$previewBox.TextAlign = 'TopRight'
$previewBox.RightToLeft = 'Yes'
$tabPreview.Controls.Add($previewBox)
$diagHint = New-Object System.Windows.Forms.Label
$diagHint.SetBounds(12, 226, 596, 20)
$diagHint.Text = 'تشخيص محلي بدون أسماء حسابات أو نصوص مشاريع / Local diagnostics without account or project text'
$tabPreview.Controls.Add($diagHint)
$diagBox = New-Object System.Windows.Forms.TextBox
$diagBox.SetBounds(12, 250, 596, 154)
$diagBox.Multiline = $true; $diagBox.ReadOnly = $true; $diagBox.ScrollBars = 'Vertical'
$diagBox.BackColor = $cardBg; $diagBox.ForeColor = $fgText
$diagBox.Font = New-Object Drawing.Font('Consolas', 8)
$tabPreview.Controls.Add($diagBox)
$btnCopyDiagnostics = New-Object System.Windows.Forms.Button
$btnCopyDiagnostics.SetBounds(12, 412, 225, 32)
$btnCopyDiagnostics.Text = 'نسخ التشخيص / Copy diagnostics'
$tabPreview.Controls.Add($btnCopyDiagnostics)
$btnRefreshPreview = New-Object System.Windows.Forms.Button
$btnRefreshPreview.SetBounds(245, 412, 280, 32)
$btnRefreshPreview.Text = 'تحديث المعاينة والتشخيص / Refresh'
$tabPreview.Controls.Add($btnRefreshPreview)
$script:previewFonts = $null
$script:previewOwnedFont = $null
function Update-InstallerPreview {
    try {
        $selItem = $cmbFont.SelectedItem
        $preset = Get-SelectedPreset
        $customPath = Get-SelectedCustomFontPath
        $family = switch ($preset) { 'NotoSansArabic' {'Noto Sans Arabic'} 'Tahoma' {'Tahoma'} 'Arial' {'Arial'} default {'Segoe UI'} }
        $fontFile = if ($preset -eq 'Custom') { $customPath } elseif ($preset -eq 'NotoSansArabic') { Resolve-PayloadPath @('assets\fonts\NotoSansArabic-Regular.ttf','fonts\NotoSansArabic-Regular.ttf') } else { '' }
        $newFonts = $null
        if ($fontFile -and (Test-Path -LiteralPath $fontFile)) {
            $newFonts = New-Object Drawing.Text.PrivateFontCollection
            $newFonts.AddFontFile($fontFile)
            if ($newFonts.Families.Count -gt 0) { $family = $newFonts.Families[0] }
        }
        $scaleVal = Get-SelectedScale

        if ($previewBox) {
            $oldFont = $script:previewOwnedFont; $oldFonts = $script:previewFonts
            $candidateFont = [Drawing.Font]::new($family, [single](11 * $scaleVal))
            $previewBox.Font = $candidateFont
            # Control.Font may retain the old instance when the new Font compares equal.
            # Disposing the old instance in that case causes a later GDI+ paint failure.
            if ([object]::ReferenceEquals($previewBox.Font, $candidateFont)) {
                $script:previewFonts = $newFonts
                $script:previewOwnedFont = $candidateFont
                if ($oldFont) { $oldFont.Dispose() }
                if ($oldFonts) { $oldFonts.Dispose() }
            } else {
                $candidateFont.Dispose()
                if ($newFonts) { $newFonts.Dispose() }
            }
            $samples = Get-PreviewCatalogSamples (Get-GuiKeywordChoices)
            $previewBox.Text = "العربية: برنامج بامبو لاب — لا لأ لإ لآ — الطباعة ثلاثية الأبعاد`nPLA 1 / model_v1.2.3mf / 0.20 mm / -5`n" + ($samples -join '   |   ')
            if ($chkSafeNoDll.Checked) { $previewBox.Text = "الوضع الآمن: خيارات خط 3D غير مطبقة / Safe Mode: 3D font options do not apply.`n" + $previewBox.Text }
        } elseif ($newFonts) { $newFonts.Dispose() }

        if ($lblInlineFontPreview) {
            $oldInFont = $script:inlinePreviewOwnedFont; $oldInFonts = $script:inlinePreviewFonts
            $inNewFonts = $null
            $inFam = $family
            if ($fontFile -and (Test-Path -LiteralPath $fontFile)) {
                $inNewFonts = New-Object Drawing.Text.PrivateFontCollection
                $inNewFonts.AddFontFile($fontFile)
                if ($inNewFonts.Families.Count -gt 0) { $inFam = $inNewFonts.Families[0] }
            }
            $inSize = [single][Math]::Max(8.5, [Math]::Min(15.5, 10.5 * $scaleVal))
            $inCand = $null
            try { $inCand = [Drawing.Font]::new($inFam, $inSize, [Drawing.FontStyle]::Regular) }
            catch { try { $inCand = [Drawing.Font]::new($inFam, $inSize, [Drawing.FontStyle]::Bold) } catch { $inCand = [Drawing.Font]::new('Segoe UI', $inSize) } }
            $lblInlineFontPreview.Font = $inCand
            if ([object]::ReferenceEquals($lblInlineFontPreview.Font, $inCand)) {
                $script:inlinePreviewFonts = $inNewFonts
                $script:inlinePreviewOwnedFont = $inCand
                if ($oldInFont) { $oldInFont.Dispose() }
                if ($oldInFonts) { $oldInFonts.Dispose() }
            } else {
                $inCand.Dispose()
                if ($inNewFonts) { $inNewFonts.Dispose() }
            }
            $lblInlineFontPreview.Text = if ($chkSafeNoDll.Checked) {
                if ($uiLang -eq 'ar') { 'الوضع الآمن: القوائم بخط النظام الافتراضي (عربي) — نصوص 3D بالإنجليزية' } else { 'Safe Mode: native menus in Arabic — 3D overlays stay English' }
            } else {
                "الطباعة ثلاثية الأبعاد — برنامج بامبو لاب  |  PLA 1  |  0.20 mm"
            }
        }
        if ($lblFontScopeInfo) {
            $isNat = ($selItem -and $selItem.NativeOk)
            $lblFontScopeInfo.RightToLeft = if ($uiLang -eq 'ar') { [System.Windows.Forms.RightToLeft]::Yes } else { [System.Windows.Forms.RightToLeft]::No }
            $lblFontScopeInfo.Text = if ($chkSafeNoDll.Checked) {
                if ($uiLang -eq 'ar') { 'معطّل في الوضع الآمن' } else { 'Inactive in Safe Mode' }
            } elseif ($isNat) {
                if ($uiLang -eq 'ar') { 'كامل البرنامج (معتمد)' } else { 'Full UI + 3D (Verified)' }
            } else {
                if ($uiLang -eq 'ar') { 'قد لا يعمل في كل النوافذ!' } else { '3D only (may clip UI!)' }
            }
            $lblFontScopeInfo.ForeColor = if ($chkSafeNoDll.Checked) { $fgMuted } elseif ($isNat) { [System.Drawing.Color]::FromArgb(130, 224, 170) } else { [System.Drawing.Color]::FromArgb(255, 214, 102) }
        }
    } catch {
        if ($previewBox) { $previewBox.Text = 'تعذر عرض الخط المختار / Preview unavailable: ' + $_.Exception.Message }
        if ($lblInlineFontPreview) { $lblInlineFontPreview.Text = 'تعذر معاينة الخط / Font preview unavailable' }
    }
}
function Update-InstallerDiagnostics {
    try { $diagBox.Text = Get-AddonDiagnostics $txtPath.Text.Trim() }
    catch { $diagBox.Text = 'Diagnostics unavailable; installation/recovery files have not been changed.' }
}
$btnRefreshPreview.Add_Click({ Update-InstallerPreview; Update-InstallerDiagnostics })
$btnCopyDiagnostics.Add_Click({
    Update-InstallerDiagnostics
    try { [Windows.Forms.Clipboard]::SetText($diagBox.Text) }
    catch { [Windows.Forms.MessageBox]::Show('Clipboard unavailable. Select and copy the diagnostic text manually.', 'BambuStudio-Arabic') | Out-Null }
})
$tabs.Add_SelectedIndexChanged({ if ($tabs.SelectedTab -eq $tabPreview) { Update-InstallerPreview; Update-InstallerDiagnostics } })
$cmbFont.Add_SelectedIndexChanged({ Update-InstallerPreview })
$cmbScale.Add_SelectedIndexChanged({ Update-InstallerPreview })
foreach ($row in $script:kwRowCtrls) {
    if ($row.cmb) { $row.cmb.Add_SelectedIndexChanged({ if ($tabs.SelectedTab -eq $tabPreview) { Update-InstallerPreview } }) }
    if ($row.txtCustom) { $row.txtCustom.Add_TextChanged({ if ($tabs.SelectedTab -eq $tabPreview) { Update-InstallerPreview } }) }
}
$form.Add_FormClosed({
    if ($tabPreview) { $tabPreview.Dispose() }
    if ($script:previewOwnedFont) { $script:previewOwnedFont.Dispose() }
    if ($script:previewFonts) { $script:previewFonts.Dispose() }
    if ($script:inlinePreviewOwnedFont) { $script:inlinePreviewOwnedFont.Dispose() }
    if ($script:inlinePreviewFonts) { $script:inlinePreviewFonts.Dispose() }
    foreach ($cf in $script:comboFontCache.Values) { if ($cf) { $cf.Dispose() } }
    foreach ($cpfc in $script:comboFontCollections) { if ($cpfc) { $cpfc.Dispose() } }
})

# Bottom Action Buttons
$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Location = New-Object System.Drawing.Point(18, 642)
$btnInstall.Size = New-Object System.Drawing.Size(188, 38)
$btnInstall.FlatStyle = "Flat"
$btnInstall.BackColor = $accent
$btnInstall.ForeColor = [System.Drawing.Color]::White
$btnInstall.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($btnInstall)

$btnSavePrefs = New-Object System.Windows.Forms.Button
$btnSavePrefs.Location = New-Object System.Drawing.Point(214, 642)
$btnSavePrefs.Size = New-Object System.Drawing.Size(154, 38)
$btnSavePrefs.FlatStyle = "Flat"
$btnSavePrefs.BackColor = $btnGray
$form.Controls.Add($btnSavePrefs)

$btnUninstall = New-Object System.Windows.Forms.Button
$btnUninstall.Location = New-Object System.Drawing.Point(376, 642)
$btnUninstall.Size = New-Object System.Drawing.Size(136, 38)
$btnUninstall.FlatStyle = "Flat"
$btnUninstall.BackColor = $btnRed
$form.Controls.Add($btnUninstall)

$btnLaunch = New-Object System.Windows.Forms.Button
$btnLaunch.Location = New-Object System.Drawing.Point(520, 642)
$btnLaunch.Size = New-Object System.Drawing.Size(138, 38)
$btnLaunch.FlatStyle = "Flat"
$btnLaunch.BackColor = $btnGray
$form.Controls.Add($btnLaunch)

$lblFooter = New-Object System.Windows.Forms.Label
$lblFooter.Location = New-Object System.Drawing.Point(210, 742)
$lblFooter.Size = New-Object System.Drawing.Size(448, 40)
$lblFooter.ForeColor = $fgMuted
$lblFooter.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$form.Controls.Add($lblFooter)

# Progress remains on the main form while controls are locked against re-entry.
$script:uiBusy = $false
$script:installStatus = New-Object Windows.Forms.Label
$script:installStatus.Location = [Drawing.Point]::new(18, 684)
$script:installStatus.Size = [Drawing.Size]::new(640, 24)
$script:installStatus.AutoEllipsis = $true
$script:installStatus.UseMnemonic = $false
$form.Controls.Add($script:installStatus)
$script:installProgress = New-Object Windows.Forms.ProgressBar
$script:installProgress.Location = [Drawing.Point]::new(18, 710)
$script:installProgress.Size = [Drawing.Size]::new(640, 18)
$script:installProgress.Visible = $false
$form.Controls.Add($script:installProgress)

function Start-InstallerOperation {
    $script:uiBusy = $true
    foreach ($control in @($tabs, $btnInstall, $btnSavePrefs, $btnUninstall, $btnLaunch, $btnLangToggle, $btnSaveLog)) { $control.Enabled = $false }
    $script:installProgress.Value = 0
    $script:installProgress.Visible = $true
    Report-InstallProgress 0 'Preparing installation...' 'جارٍ تحضير العملية...'
}

function Finish-InstallerOperation {
    $script:uiBusy = $false
    foreach ($control in @($tabs, $btnInstall, $btnSavePrefs, $btnUninstall, $btnLaunch, $btnLangToggle, $btnSaveLog)) { $control.Enabled = $true }
    Sync-SafeModeControlStates
}

$form.Add_FormClosing({ param($sender, $eventArgs) if ($script:uiBusy) { $eventArgs.Cancel = $true } })


function Export-HookLog {
    param([Parameter(Mandatory=$true)][string]$Destination)
    $source = Join-Path $env:APPDATA 'BambuStudio\arabic_hook.log'
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw 'arabic_hook.log was not found. Enable logging in Full Mode, save preferences, restart Bambu Studio and reproduce the issue. Safe Mode does not generate this runtime log.' }
    $destinationPath = [IO.Path]::GetFullPath($Destination)
    if ($destinationPath.Equals([IO.Path]::GetFullPath($source), [StringComparison]::OrdinalIgnoreCase)) { throw 'Choose a different destination; the original log must remain unchanged.' }
    $temporary = Join-Path ([IO.Path]::GetDirectoryName($destinationPath)) ('.arabic-log-' + [guid]::NewGuid().ToString('N') + '.tmp')
    $inputFile = $null; $outputFile = $null
    try {
        $inputFile = [IO.File]::Open($source, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
        $outputFile = [IO.File]::Open($temporary, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $inputFile.CopyTo($outputFile)
        $outputFile.Flush($true); $outputFile.Dispose(); $outputFile = $null
        $inputFile.Dispose(); $inputFile = $null
        if ([IO.File]::Exists($destinationPath)) { [IO.File]::Replace($temporary, $destinationPath, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $destinationPath) }
    } finally {
        if ($inputFile) { $inputFile.Dispose() }
        if ($outputFile) { $outputFile.Dispose() }
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    }
}

$btnSaveLog = New-Object Windows.Forms.Button
$btnSaveLog.SetBounds(18, 742, 180, 30)
$btnSaveLog.FlatStyle = 'Flat'
$btnSaveLog.BackColor = $btnGray
$form.Controls.Add($btnSaveLog)
$btnSaveLog.Add_Click({
    if ($script:uiBusy) { return }
    $source = Join-Path $env:APPDATA 'BambuStudio\arabic_hook.log'
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        $message = if ($uiLang -eq 'ar') {
            "لم يُعثر على arabic_hook.log.`n`nفعّل سجل التشخيص في الوضع الكامل، واحفظ التفضيلات، ثم أعد تشغيل Bambu Studio وكرر المشكلة.`nالوضع الآمن لا ينشئ سجل DLL هذا."
        } else {
            "arabic_hook.log was not found.`n`nEnable diagnostic logging in Full Mode, save preferences, restart Bambu Studio and reproduce the issue.`nSafe Mode does not generate this DLL log."
        }
        [void][Windows.Forms.MessageBox]::Show($form, $message, 'BambuStudio-Arabic', 'OK', 'Information')
        return
    }
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.FileName = 'arabic_hook.log'
    $dialog.Filter = 'Log files (*.log)|*.log|All files (*.*)|*.*'
    $dialog.DefaultExt = 'log'; $dialog.AddExtension = $true; $dialog.OverwritePrompt = $true
    $dialog.Title = if ($uiLang -eq 'ar') { 'حفظ نسخة من سجل التشخيص' } else { 'Save diagnostic log copy' }
    try {
        if ($dialog.ShowDialog($form) -ne 'OK') { return }
        Export-HookLog $dialog.FileName
        $message = if ($uiLang -eq 'ar') { 'تم حفظ نسخة من سجل التشخيص.' } else { 'Diagnostic log copy saved.' }
        [void][Windows.Forms.MessageBox]::Show($form, $message, 'BambuStudio-Arabic', 'OK', 'Information')
    } catch { [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'BambuStudio-Arabic', 'OK', 'Error') }
    finally { $dialog.Dispose() }
})


function Refresh-Status {
    $d = $txtPath.Text.Trim()
    $exeOk = ($d -and (Test-Path (Join-Path $d "bambu-studio.exe")))
    $hookOk = ($d -and (Test-IsOurHookDll (Join-Path $d "dbgeng.dll")))
    $moOk = ($d -and (Test-Path (Join-Path $d "resources\i18n\ar\BambuStudio.mo")))
    $recordedMode = ''
    $manifestPresent = ($d -and (Test-Path -LiteralPath (Get-ManifestPath $d)))
    try { if ($manifestPresent) { $recordedMode = (Read-InstallManifest $d).mode } } catch { $recordedMode = 'invalid' }
    $safeOk = ($d -and $recordedMode -eq 'safe_nodll')
    $legacyFiles = if ($exeOk -and -not $manifestPresent) { @(Get-DetectedLegacyLocalizationFiles $d) } else { @() }
    $hasLegacy = ($legacyFiles.Count -gt 0)
    $running = [bool](Test-BambuRunningInDir $d)
    $btnKillApp.Visible = $running
    $sac = Get-SmartAppControlState
    $syncState = if ($exeOk) { Get-BambuSyncState $d } else { @{ has_manifest = $false; needs_update = $false; reason = 'not-found' } }
    $versionSummary = Get-BambuVersionSummary $d
    $ver = $versionSummary.installed
    $lblVersions.Text = "المثبت / Installed: $ver`nآخر إصدار مختبر / Last tested: $($versionSummary.latest_tested)"
    $lblVersions.ForeColor = if ($versionSummary.state -eq 'tested' -and -not $syncState.needs_update) { $accent } else { [Drawing.Color]::FromArgb(255,214,102) }
    $verTag = if ($ver -and $ver -ne "unknown") { " (v$ver)" } else { "" }
    $untested = $versionSummary.state -in @('untested','newer-untested','unknown')

    if ($uiLang -eq "ar") {
        if (-not $exeOk) {
            $lblStatus.Text = "الحالة: لم يتم العثور على bambu-studio.exe في هذا المسار."
        } elseif ($recordedMode -eq 'invalid') {
            $lblStatus.Text = "الحالة: سجل الاسترجاع (arabic_manifest.json) غير صالح$verTag — يمكنك التحديث أو فرض الإزالة للتنظيف."
        } elseif ($syncState.needs_update) {
            $lblStatus.Text = "الحالة: تم تحديث Bambu Studio منذ آخر تثبيت للتعريب — اضغط «تثبيت / تحديث التعريب» لإعادة تطبيق تفضيلاتك."
        } elseif ($hookOk -and $moOk) {
            $lblStatus.Text = "الحالة: ملفات التعريب الكامل مثبتة؛ تحقق من قدرات التشغيل في التشخيص$verTag."
        } elseif ($safeOk) {
            $lblStatus.Text = "الحالة: التعريب مُثبّت بالوضع الآمن بدون DLL$verTag (عبر خانة Türkçe)."
        } elseif ($hasLegacy) {
            $lblStatus.Text = "الحالة: تم رصد ملفات تعريب قديمة أو يدوية ($($legacyFiles.Count))$verTag — اضغط تثبيت للترقية أو إزالة للتنظيف."
        } else {
            $lblStatus.Text = "الحالة: تم العثور على Bambu Studio$verTag — التعريب غير مُثبّت بعد."
        }
        if ($untested) {
            $lblStatus.Text += "`r`nهذا الإصدار خارج القائمة المختبرة أو غير معروف. راجع قدرات التشغيل في التشخيص."
        }
        if ($running) { $lblStatus.Text += "`r`nتنبيه: البرنامج يعمل حالياً من هذا المجلد — أغلقه قبل التثبيت." }
    } else {
        if (-not $exeOk) {
            $lblStatus.Text = "Status: bambu-studio.exe not found in selected folder."
        } elseif ($recordedMode -eq 'invalid') {
            $lblStatus.Text = "Status: Recovery manifest is invalid or corrupted$verTag — click Install to override or Uninstall to clean."
        } elseif ($syncState.needs_update) {
            $lblStatus.Text = "Status: Bambu Studio updated since last localization install — click 'Install / Update' to re-apply settings."
        } elseif ($hookOk -and $moOk) {
            $lblStatus.Text = "Status: Full Arabic files installed; runtime unverified$verTag."
        } elseif ($safeOk) {
            $lblStatus.Text = "Status: Arabic UI installed in Safe Mode (No DLL)$verTag (via Türkçe slot)."
        } elseif ($hasLegacy) {
            $lblStatus.Text = "Status: Legacy or manual localization files detected ($($legacyFiles.Count))$verTag — Install to upgrade or Uninstall to clean."
        } else {
            $lblStatus.Text = "Status: Bambu Studio found$verTag — Arabic UI not installed yet."
        }
        if ($untested) {
            $lblStatus.Text += "`r`nNotice: Version $ver is newer than tested builds (runtime hooks decline safely if incompatible)."
        }
        if ($running) { $lblStatus.Text += "`r`nNote: Bambu Studio is running from this folder — close it before installing." }
    }

    if ($lblSacPreflight) {
        if ($sac -eq 1) {
            $lblSacPreflight.ForeColor = [System.Drawing.Color]::FromArgb(255, 214, 102)
            $lblSacPreflight.Text = if ($uiLang -eq 'ar') {
                'فحص حماية Windows (Smart App Control): مُفعّلة — يُنصح بتفعيل الوضع الآمن لتجنّب خطأ 0xc0e90002.'
            } else {
                'Smart App Control preflight: ON — Safe Mode (No DLL) recommended to avoid error 0xc0e90002.'
            }
        } elseif ($sac -eq 2) {
            $lblSacPreflight.ForeColor = [System.Drawing.Color]::FromArgb(165, 200, 245)
            $lblSacPreflight.Text = if ($uiLang -eq 'ar') {
                'فحص حماية Windows (Smart App Control): في وضع التقييم (Evaluation) — يدعم الكامل أو الآمن حسب تقييم النظام.'
            } else {
                'Smart App Control preflight: Evaluation mode — Full Mode or Safe Mode available depending on OS trust.'
            }
        } elseif ($syncState.needs_update) {
            $lblSacPreflight.ForeColor = [System.Drawing.Color]::FromArgb(255, 214, 102)
            $lblSacPreflight.Text = if ($uiLang -eq 'ar') {
                'تحديث البرنامج: تم اكتشاف تغيير في BambuStudio.dll — أعد التثبيت الآن لمزامنة تفضيلاتك.'
            } else {
                'App update detected: BambuStudio.dll changed — click Install / Update to re-apply saved preferences.'
            }
        } else {
            $lblSacPreflight.ForeColor = $fgMuted
            $lblSacPreflight.Text = if ($uiLang -eq 'ar') {
                'فحص حماية Windows (Smart App Control): غير مُفعّلة — التثبيت الكامل (بما يشمل أداة النص 3D) متاح.'
            } else {
                'Smart App Control preflight: OFF — Full Mode (including 3D Text shaping & overlays) is ready.'
            }
        }
    }
    Sync-SafeModeControlStates
    Update-InstallerPreview
}

function Apply-UiStrings {
    if ($tabPreview) { $tabPreview.Text = if ($uiLang -eq 'ar') { 'معاينة وتشخيص' } else { 'Preview & diagnostics' } }
    $rtlMode = if ($uiLang -eq "ar") { [System.Windows.Forms.RightToLeft]::Yes } else { [System.Windows.Forms.RightToLeft]::No }
    foreach ($ctrl in @($script:installStatus, $lblTitle, $lblSub, $lblStatus, $lblFont, $lblScale, $lblKwHint, $lblFooter, $lblSacPreflight, $lblHelperIntro, $lblHelperIn, $lblHelperOut, $chkHelperJoin, $chkHelperReverse, $chkHelperStripMarks, $chkSetAr, $chkWebRtl, $chkBidi, $chkHms, $chkEnabled, $chkLog, $chkSafeNoDll)) {
        if ($ctrl) { $ctrl.RightToLeft = $rtlMode }
    }
    $kwCount = if ($glossaryData -and $glossaryData.keywords) { $glossaryData.keywords.Count } else { 0 }
    if ($uiLang -eq "ar") {
        $form.Text = "تعريب Bambu Studio — المثبّت والتفضيلات"
        $lblTitle.Text = "تعريب برنامج Bambu Studio"
        $lblSub.Text = "واجهة عربية كاملة مع تخصيص الخط والمصطلحات (بدون تعديل الملفات التنفيذية)"
        $btnLangToggle.Text = "English"
        $tabGeneral.Text = "التثبيت والخطوط"
        $tabKeywords.Text = "مصطلحات الطباعة ($kwCount)"
        $tabTextHelper.Text = "محضّر النص ثلاثي الأبعاد"
        $grpPath.Text = "مجلد تثبيت Bambu Studio"
        $btnBrowse.Text = "استعراض..."
        $btnKillApp.Text = "إغلاق البرنامج"
        $grpPrefs.Text = "التخصيص وتفضيلات الخط"
        $lblFont.Text = "خط الوضع الكامل (النوافذ و3D):"
        $lblScale.Text = "حجم الخط (الوضع الكامل):"
        $chkSetAr.Text = "تعيين العربية لغةً افتراضية عند التشغيل"
        $chkWebRtl.Text = "تفعيل اتجاه اليمين لليسار (RTL) في الصفحة الرئيسية والنوافذ الداخلية"
        $chkBidi.Text = "تفعيل ربط الحروف العربية واتجاه النص في واجهة العرض ثلاثي الأبعاد"
        $chkHms.Text = "إنشاء ملفات احتياطية لرموز أخطاء الطابعة (HMS)"
        $chkEnabled.Text = "تفعيل الإضافة العربية عند تشغيل البرنامج"
        $chkLog.Text = "تفعيل ملف سجل التشخيص (arabic_hook.log)"
        $chkSafeNoDll.Text = "الوضع الآمن بدون مكتبة dbgeng.dll (يحُل خطأ 0xc0e90002 عند تفعيل Smart App Control)"
        $lblKwHint.Text = "اختر النطق العربي (سيم/نوزل/إكسترودر)، أو مرادفاً عربياً، أو الإنجليزية، أو نصاً مخصصاً:"
        $btnKwPresetPhonetic.Text = "نطق عربي للكل (صوتي)"
        $btnKwPresetEnglish.Text = "الإنجليزية للكل"
        $btnKwReset.Text = "الافتراضي للكل"
        $lblKwSearch.Text = "بحث:"
        $lblKwColTerm.Text = "المصطلح / المفهوم (EN — AR)"
        $lblKwColChoice.Text = "الاختيار المفضل / نص مخصص (مفرد / جمع)"
        $lblHelperIntro.Text = "أداة مساعدة لمستخدمي الوضع الآمن (بدون DLL) أو أي تطبيق لا يدعم تشكيل العربية: تحوّل النص ليكون متصلاً وجاهزاً للّصق في أداة النص 3D (ملاحظة: في الوضع الآمن يظهر مربع الإدخال كـ ???? بينما يتجسّم المجسم متصلاً عند استخدام خط عربي)."
        $lblHelperIn.Text = "أدخل النص العربي الأصلي:"
        $chkHelperJoin.Text = "ربط الحروف العربية وتكوين لام ألف (Presentation Forms-B)"
        $chkHelperReverse.Text = "عكس الترتيب البصري ليتناسب مع أداة النص بدون DLL (LTR <- RTL)"
        $chkHelperStripMarks.Text = "إزالة الحركات والتشكيل (اختياري)"
        $btnHelperClear.Text = "مسح"
        $lblHelperOut.Text = "النص الجاهز للّصق:"
        $btnHelperCopy.Text = "تشكيل ونسخ للحافظة"
        $btnInstall.Text = "تثبيت / تحديث التعريب"
        $btnSavePrefs.Text = "حفظ التفضيلات فقط"
        $btnUninstall.Text = "إلغاء التثبيت"
        $btnLaunch.Text = "تشغيل البرنامج"
        $btnSaveLog.Text = "حفظ سجل التشخيص"
        $lblFooter.Text = "تُحفظ اختيارات الخط والمصطلحات تلقائياً في %APPDATA% وتُنشأ نسخ احتياطية آمنة عبر arabic_manifest.json."
        $toolTip.SetToolTip($cmbFont, "الخطوط المعتمدة (Segoe UI / Tahoma / Arial) تغطي كل النوافذ و3D، بينما قد لا تعمل Noto Sans Arabic والخطوط المخصصة في كل النوافذ.")
        $toolTip.SetToolTip($cmbScale, "حجم خط الوضع الكامل للنوافذ و3D؛ الحد الأدنى للنوافذ 12 نقطة. أعد تشغيل البرنامج.")
        $toolTip.SetToolTip($chkSetAr, "يضبط لغة البدء في BambuStudio.conf تلقائياً (العربية في الكامل، أو Türkçe في الوضع الآمن) ويستعيد لغتك السابقة عند الإزالة")
        $toolTip.SetToolTip($chkSafeNoDll, "يتفادى خطأ 0xc0e90002 مع Smart App Control دون لمس حماية ويندوز؛ القوائم والويب بالعربية و3D بالإنجليزية")
        $toolTip.SetToolTip($btnInstall, "يثبّت أو يحدّث ملفات التعريب مع حفظ نسخ احتياطية وإثبات الملكية")
        $toolTip.SetToolTip($btnSavePrefs, "يحفظ الخط والمصطلحات في %APPDATA%؛ إذا كان خيار لغة البدء غير محدد فلن يغيّر لغة البرنامج")
        $toolTip.SetToolTip($btnUninstall, "يزيل فقط الملفات التي أنشأتها الإضافة ويستعيد النسخ الاحتياطية ولغتك الأصلية")
    } else {
        $form.Text = "BambuStudio-Arabic — Installer & Preferences"
        $lblTitle.Text = "Bambu Studio Arabic Localization"
        $lblSub.Text = "Non-destructive Arabic UI add-on with custom font & 3D terminology controls"
        $btnLangToggle.Text = "العربية"
        $tabGeneral.Text = "Install & Font"
        $tabKeywords.Text = "3D Keywords ($kwCount)"
        $tabTextHelper.Text = "3D Text Helper"
        $grpPath.Text = "Bambu Studio Installation Folder"
        $btnBrowse.Text = "Browse..."
        $btnKillApp.Text = "Close Bambu Studio"
        $grpPrefs.Text = "Font && Display Preferences"
        $lblFont.Text = "Full Mode font:"
        $lblScale.Text = "Full Mode font size:"
        $chkSetAr.Text = "Set startup language to Arabic (ar) in BambuStudio.conf"
        $chkWebRtl.Text = "Enable RTL layout in Home, Wizard, and Device Web pages"
        $chkBidi.Text = "Enable Arabic letter shaping & BiDi reordering in 3D overlays"
        $chkHms.Text = "Generate offline HMS printer error fallback files"
        $chkEnabled.Text = "Enable Arabic runtime add-on"
        $chkLog.Text = "Enable diagnostic hook log (arabic_hook.log)"
        $chkSafeNoDll.Text = "Safe Mode: No DLL (bypasses Windows Smart App Control 0xc0e90002)"
        $lblKwHint.Text = "Choose Phonetic Arabic (سيم/نوزل), Arabic synonym, English, or Custom per term:"
        $btnKwPresetPhonetic.Text = "Phonetic Arabic All"
        $btnKwPresetEnglish.Text = "English All"
        $btnKwReset.Text = "Reset All"
        $lblKwSearch.Text = "Find:"
        $lblKwColTerm.Text = "3D Printing Concept (EN — AR)"
        $lblKwColChoice.Text = "Preferred Term / Custom Input (singular / plural)"
        $lblHelperIntro.Text = "Helper for Safe Mode (No-DLL) users or apps without Arabic shaping: converts text into connected glyphs ready to paste into the 3D Text Tool (Note: in Safe Mode the ImGui input box shows ???? while the generated 3D mesh renders connected when using an Arabic font)."
        $lblHelperIn.Text = "Enter logical Arabic text:"
        $chkHelperJoin.Text = "Join Arabic letters & Lam-Alef ligatures (Presentation Forms-B)"
        $chkHelperReverse.Text = "Reverse visual BiDi order for non-DLL 3D Text Tool (RTL -> LTR)"
        $chkHelperStripMarks.Text = "Strip diacritics / tashkeel (optional)"
        $btnHelperClear.Text = "Clear"
        $lblHelperOut.Text = "Formatted output ready to copy:"
        $btnHelperCopy.Text = "Shape && Copy to Clipboard"
        $btnInstall.Text = "Install / Update"
        $btnSavePrefs.Text = "Save Preferences"
        $btnUninstall.Text = "Uninstall"
        $btnLaunch.Text = "Launch App"
        $btnSaveLog.Text = "Save diagnostic log"
        $lblFooter.Text = "Settings save to %APPDATA% and backups are tracked safely in arabic_manifest.json."
        $toolTip.SetToolTip($cmbFont, "Verified fonts (Segoe UI / Tahoma / Arial) cover all dialogs + 3D; Noto Sans Arabic, other Windows fonts, and custom TTFs are for 3D/ImGui and may not work properly in all dialogs.")
        $toolTip.SetToolTip($cmbScale, "Full Mode font size (75% - 160%). Native dialogs have a 12-point minimum. Restart Bambu Studio.")
        $toolTip.SetToolTip($chkSetAr, "Updates startup language in BambuStudio.conf ('ar' or Safe Mode 'tr_TR') and restores your prior language on uninstall")
        $toolTip.SetToolTip($chkSafeNoDll, "Avoids 0xc0e90002 with Smart App Control ON without changing Windows security settings; uses Türkçe slot cleanly")
        $toolTip.SetToolTip($btnInstall, "Installs or updates Arabic UI with version-aware backups in arabic_manifest.json")
        $toolTip.SetToolTip($btnSavePrefs, "Saves font & keyword choices; leaves BambuStudio.conf language untouched when startup box is unchecked")
        $toolTip.SetToolTip($btnUninstall, "Removes only add-on owned files and restores verified backups and original language")
    }
    Populate-KeywordDropdowns
    Refresh-Status
}

function Get-SelectedPreset {
    $sel = $cmbFont.SelectedItem
    if ($sel -and $sel.Preset) { return [string]$sel.Preset }
    return "SegoeUI"
}

function Get-SelectedCustomFontPath {
    $sel = $cmbFont.SelectedItem
    if ($sel) {
        if ($sel.IsBrowse) { return [string]$script:pickedCustomTtf }
        if ($sel.Preset -eq 'Custom') { return [string]$sel.File }
    }
    return [string]$script:pickedCustomTtf
}

function Get-SelectedScale {
    $idx = $cmbScale.SelectedIndex
    if ($idx -lt 0 -or $idx -ge $scaleValues.Count) { return 1.1 }
    return [double]::Parse($scaleValues[$idx], [System.Globalization.CultureInfo]::InvariantCulture)
}

$btnLangToggle.Add_Click({
    $script:uiLang = if ($script:uiLang -eq "ar") { "en" } else { "ar" }
    Apply-UiStrings
})

$btnBrowse.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.SelectedPath = $txtPath.Text
    if ($fbd.ShowDialog() -eq "OK") {
        $txtPath.Text = $fbd.SelectedPath
        Refresh-Status
    }
})

$btnKillApp.Add_Click({
    Get-Process -Name "bambu-studio" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
    Refresh-Status
})

$btnSavePrefs.Add_Click({
    if (-not (Confirm-FontCompatibilityWarning -SkipIfConfirmed)) { return }
    $preset = Get-SelectedPreset
    $scale = Get-SelectedScale
    $customFontPath = Get-SelectedCustomFontPath
    if ($preset -eq "Custom" -and -not $customFontPath) {
        [System.Windows.Forms.MessageBox]::Show("Please pick a custom .ttf font file first.", "BambuStudio-Arabic")
        return
    }
    $pair = Get-FontPairForPreset -Preset $preset -CustReg $customFontPath -CustBold ""
    Write-AddonIni -Enabled $chkEnabled.Checked -Logging $chkLog.Checked -Bidi $chkBidi.Checked `
        -Scale $scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $chkWebRtl.Checked -SafeNoDll $chkSafeNoDll.Checked
    [void](Save-UserKeywords -Choices (Get-GuiKeywordChoices))
    if ($chkSetAr.Checked) {
        $confLang = if ($chkSafeNoDll.Checked) { "tr_TR" } else { "ar" }
        Set-BambuLanguageConf -UseArabic $true -LangCode $confLang
    }
    $msg = if ($uiLang -eq "ar") { "تم حفظ التفضيلات والمصطلحات! لتطبيق تغيير المصطلحات في القوائم، اضغط 'تثبيت / تحديث التعريب'." } else { "Preferences and keywords saved! Click 'Install / Update' to apply keyword changes inside Bambu Studio." }
    [System.Windows.Forms.MessageBox]::Show($msg, "BambuStudio-Arabic", "OK", "Information") | Out-Null
})

$btnInstall.Add_Click({
    if ($script:uiBusy) { return }
    $d = $txtPath.Text.Trim()
    if (-not $d -or -not (Test-Path (Join-Path $d "bambu-studio.exe"))) {
        $err = if ($uiLang -eq "ar") { "يرجى اختيار مجلد Bambu Studio الصحيح." } else { "Please select a valid Bambu Studio folder." }
        [System.Windows.Forms.MessageBox]::Show($err, "BambuStudio-Arabic", "OK", "Warning") | Out-Null
        return
    }
    if ((Test-BambuRunningInDir $d)) {
        $qRun = if ($uiLang -eq "ar") {
            "برنامج Bambu Studio قيد التشغيل حالياً.`nاحفظ أي مشروع مفتوح أولاً.`n`nهل تريد إغلاق البرنامج الآن ومتابعة التثبيت؟"
        } else {
            "Bambu Studio is currently running.`nSave any open project first.`n`nClose Bambu Studio now and continue installing?"
        }
        $closeAns = [System.Windows.Forms.MessageBox]::Show($qRun, "BambuStudio-Arabic", "YesNo", "Question")
        if ($closeAns -ne "Yes") {
            Refresh-Status
            return
        }
        Get-Process -Name "bambu-studio" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 700
        Refresh-Status
    }

    $bambuVer = Get-BambuAppVersion $d
    if ($bambuVer -and $bambuVer -ne "unknown" -and ($script:TestedBambuVersions -notcontains $bambuVer)) {
        $vMsg = if ($uiLang -eq "ar") {
            "تم رصد إصدار جديد أو غير مختبر من Bambu Studio ($bambuVer).`nتم التحقق سابقاً من: $($script:TestedBambuVersions -join ', ').`n`nملاحظة أمان: في حال تغيرت البنية الداخلية، تتوقف الإضافة عن الربط تلقائياً دون تعارض أو تعديل على الملفات الأصلية.`nهل تريد متابعة التثبيت؟"
        } else {
            "Detected Bambu Studio version $bambuVer, which is outside the tested list ($($script:TestedBambuVersions -join ', ')).`n`nNote: Features may be unavailable if internal structures changed. Check diagnostics after launch.`nContinue installation?"
        }
        if ([System.Windows.Forms.MessageBox]::Show($vMsg, "BambuStudio-Arabic", "YesNo", "Warning") -ne "Yes") {
            return
        }
    }

    if ((Get-SmartAppControlState) -eq 1 -and -not $chkSafeNoDll.Checked) {
        $warn = if ($uiLang -eq "ar") {
            "تم رصد تفعيل حماية Smart App Control في ويندوز 11.`nسيمنع النظام تحميل مكتبة dbgeng.dll ويظهر خطأ 0xc0e90002 دون تغيير مستوى حماية جهازك.`n`nننصح بتفعيل (الوضع الآمن بدون DLL) ليعمل التعريب بسلاسة:`n• نعم (Yes): تفعيل الوضع الآمن بدون DLL والمتابعة.`n• لا (No): متابعة التثبيت الكامل على مسؤوليتك.`n• إلغاء (Cancel): إلغاء التثبيت."
        } else {
            "Windows 11 Smart App Control is ON. Windows will block unsigned dbgeng.dll (error 0xc0e90002).`n`nSwitching to Safe Mode (No DLL) keeps Windows protection ON and avoids 0xc0e90002:`n• Yes: Enable Safe Mode (No DLL) and continue (Recommended).`n• No: Continue Full Mode installation.`n• Cancel: Abort."
        }
        $ans = [System.Windows.Forms.MessageBox]::Show($warn, "Smart App Control", "YesNoCancel", "Warning")
        if ($ans -eq "Cancel") { return }
        if ($ans -eq "Yes") {
            $chkSafeNoDll.Checked = $true
            Sync-SafeModeControlStates
        }
    }

    # Mode transition guidance if switching between Full Mode and Safe Mode
    $hadDll = Test-Path (Join-Path $d "dbgeng.dll")
    $hadSafe = ((Test-Path (Join-Path $d "resources\i18n\tr\BambuStudio.mo.pre_arabic_bak")) -or ((Test-Path (Join-Path $d "arabic_manifest.json")) -and ((Read-InstallManifest $d).mode -eq "safe_nodll")))
    if ($hadDll -and $chkSafeNoDll.Checked) {
        $swMsg = if ($uiLang -eq "ar") {
            "سيتم التبديل من التثبيت الكامل إلى الوضع الآمن (بدون DLL):`n• سيتم حذف dbgeng.dll وتفعيل التعريب في خانة اللغة التركية (Türkçe) مع حفظ نسخة احتياطية.`n• ستصبح نصوص العرض ثلاثي الأبعاد بالإنجليزية بينما تبقى القوائم والويب بالعربية.`nهل تريد المتابعة؟"
        } else {
            "Switching from Full Mode to Safe Mode (No DLL):`n• dbgeng.dll will be removed and Arabic will load via the Türkçe language slot (Turkish files backed up).`n• 3D viewport overlays will appear in English; menus and web pages remain Arabic.`nContinue?"
        }
        if ([System.Windows.Forms.MessageBox]::Show($swMsg, "BambuStudio-Arabic", "YesNo", "Information") -ne "Yes") { return }
    } elseif ($hadSafe -and -not $chkSafeNoDll.Checked) {
        $swMsg = if ($uiLang -eq "ar") {
            "سيتم التبديل من الوضع الآمن إلى التثبيت الكامل:`n• سيتم استعادة ملفات اللغة التركية الأصلية واستخدام مكتبة dbgeng.dll لتعريب القوائم والعرض ثلاثي الأبعاد عبر خانة (العربية).`nهل تريد المتابعة؟"
        } else {
            "Switching from Safe Mode to Full Mode:`n• Original Turkish files will be restored and dbgeng.dll will enable full Arabic UI + 3D viewport overlays under the Arabic slot.`nContinue?"
        }
        if ([System.Windows.Forms.MessageBox]::Show($swMsg, "BambuStudio-Arabic", "YesNo", "Information") -ne "Yes") { return }
    }

    if (-not (Confirm-FontCompatibilityWarning -SkipIfConfirmed)) { return }
    $preset = Get-SelectedPreset
    $scale = Get-SelectedScale
    $customFontPath = Get-SelectedCustomFontPath
    if ($preset -eq "Custom" -and -not $customFontPath) {
        [System.Windows.Forms.MessageBox]::Show("Please pick a custom .ttf font file first.", "BambuStudio-Arabic")
        return
    }

    function Invoke-GuiInstallAttempt {
        param([bool]$ForceInstall = $false)
        $needsAdmin = Test-DirNeedsAdmin $d
        if ($needsAdmin -and -not (Test-IsAdmin)) {
            $fwd = @(
                "-BambuDir", "`"$d`"", "-Silent",
                "-FontPreset", $preset,
                "-FontScale", $scale.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture),
                "-KeywordsFile", "`"$savedKwPath`"",
                "-SetLanguageConfig", "0",
                "-WebRtl", $(if ($chkWebRtl.Checked) { "1" } else { "0" }),
                "-BidiShaping", $(if ($chkBidi.Checked) { "1" } else { "0" }),
                "-HmsFallback", $(if ($chkHms.Checked) { "1" } else { "0" }),
                "-EnableLogging", $(if ($chkLog.Checked) { "1" } else { "0" }),
                "-AddonEnabled", $(if ($chkEnabled.Checked) { "1" } else { "0" }),
                "-SafeModeNoDll", $(if ($chkSafeNoDll.Checked) { "1" } else { "0" })
            )
            if ($ForceInstall) { $fwd += "-Force" }
            if ($preset -eq "Custom" -and $customFontPath) {
                $fwd += @("-CustomFontRegular", "`"$customFontPath`"")
            }
            $rc = Run-ElevatedAction -ExtraArgs $fwd
            if ($rc -ne 0) { throw "Installer exited with code $rc" }
            if ($chkSetAr.Checked) { Set-BambuLanguageConf -UseArabic $true -LangCode $confLang }
        } else {
            Invoke-InstallCore -TargetDir $d -Preset $preset -CustReg $customFontPath -CustBold "" `
                -Scale $scale -UseArConf $chkSetAr.Checked -UseWebRtl $chkWebRtl.Checked -UseBidi $chkBidi.Checked `
                -UseHms $chkHms.Checked -UseLog $chkLog.Checked -UseEnabled $chkEnabled.Checked -KwJsonPath $savedKwPath -UseSafeNoDll $chkSafeNoDll.Checked -UseForce $ForceInstall
        }
    }

    Start-InstallerOperation
    try {
        $pair = Get-FontPairForPreset -Preset $preset -CustReg $customFontPath -CustBold ""
        Write-AddonIni -Enabled $chkEnabled.Checked -Logging $chkLog.Checked -Bidi $chkBidi.Checked `
            -Scale $scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $chkWebRtl.Checked -SafeNoDll $chkSafeNoDll.Checked
        $savedKwPath = Save-UserKeywords -Choices (Get-GuiKeywordChoices)
        $confLang = if ($chkSafeNoDll.Checked) { "tr_TR" } else { "ar" }

        $completed = $false
        try {
            Invoke-GuiInstallAttempt -ForceInstall $false
            $completed = $true
        } catch {
            $errText = $_.Exception.Message
            if (-not (Test-IsBackupOrVerificationFailure $errText)) { throw }
            Report-InstallProgress 0 'Backup or verification check failed.' 'فشل التحقق من النسخ الاحتياطي أو سجل التثبيت.'
            $forceMsg = if ($uiLang -eq "ar") {
                "فشل التحقق من النسخ الاحتياطي أو ملفات التثبيت السابقة:`n`n$errText`n`nقد يحدث هذا بسبب بقايا تعريب قديم أو تغيّر النسخ الاحتياطية.`nهل تريد فرض تثبيت التعريب الآن (تصفير السجلات/النسخ الاحتياطية المتعارضة وإعادة تثبيت التعريب)؟"
            } else {
                "Backup or installation verification failed:`n`n$errText`n`nThis usually happens due to legacy localization leftovers or mismatched backup files.`nDo you want to force installation (reset conflicting backup/recovery records and install localization)?"
            }
            if ([System.Windows.Forms.MessageBox]::Show($form, $forceMsg, "BambuStudio-Arabic", "YesNo", "Warning") -ne "Yes") {
                Refresh-Status
                return
            }
            Invoke-GuiInstallAttempt -ForceInstall $true
            $completed = $true
        }
        if (-not $completed) { return }
        Report-InstallProgress 100 'Operation completed.' 'اكتملت العملية.'
        Refresh-Status
        $okMsg = if ($uiLang -eq "ar") {
            if ($chkSafeNoDll.Checked) {
                "تم تثبيت التعريب بالوضع الآمن بنجاح!`n`nالخطوة التالية:`n• شغّل Bambu Studio — تم تفعيل خانة (Türkçe) تلقائياً لتعرض الواجهة العربية بدون DLL.`n• لتغييرات اللغة مستقبلاً اختر (Türkçe) من التفضيلات (Preferences -> Language).`n• تم حفظ النسخ الاحتياطية في arabic_manifest.json لإزالة نظيفة في أي وقت."
            } else {
                "تم تثبيت التعريب وتطبيق الخط والمصطلحات بنجاح!`n`nالخطوة التالية:`n• شغّل Bambu Studio — إذا لم تفتح الواجهة بالعربية تلقائياً، افتح Preferences -> Language واختر (العربية) ثم أعد التشغيل.`n• تم حفظ النسخ الاحتياطية وإثبات الملكية في arabic_manifest.json."
            }
        } else {
            if ($chkSafeNoDll.Checked) {
                "Arabic UI installed in Safe Mode (No DLL)!`n`nNext steps:`n• Launch Bambu Studio — the Türkçe slot is configured to display Arabic UI safely without any DLL.`n• If changing language inside Settings later, pick Türkçe.`n• Backups and ownership are recorded in arabic_manifest.json."
            } else {
                "Arabic UI, font settings, and custom keywords installed!`n`nNext steps:`n• Launch Bambu Studio — if it still opens in English, open Preferences -> Language, choose Arabic (العربية), and restart.`n• Backups and ownership are tracked in arabic_manifest.json."
            }
        }
        [System.Windows.Forms.MessageBox]::Show($okMsg, "BambuStudio-Arabic", "OK", "Information") | Out-Null
    } catch {
        Report-InstallProgress 0 'Operation failed or was cancelled; see details.' 'فشلت العملية أو أُلغيت؛ راجع التفاصيل.'
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Error", "OK", "Error") | Out-Null
    } finally { Finish-InstallerOperation }
})

$btnUninstall.Add_Click({
    if ($script:uiBusy) { return }
    $d = $txtPath.Text.Trim()
    if (-not $d -or -not (Test-Path (Join-Path $d "bambu-studio.exe"))) { return }
    if (Test-BambuRunningInDir $d) {
        $err = if ($uiLang -eq "ar") { "برنامج Bambu Studio قيد التشغيل من هذا المجلد. أغلقه أولاً قبل الإزالة." } else { "Bambu Studio is running from this folder. Close it first before uninstalling." }
        [System.Windows.Forms.MessageBox]::Show($err, "BambuStudio-Arabic", "OK", "Warning") | Out-Null
        return
    }
    $qUninst = if ($uiLang -eq "ar") {
        "هل تريد بالتأكيد إزالة تعريب Bambu Studio؟`n• ستُحذف ملفات الإضافة المسجّلة وأي بقايا تعريب قديمة تم التحقق منها، وتُستعاد ملفاتك ولغتك السابقة تلقائياً.`n• ستبقى اختياراتك للمصطلحات والخطوط محفوظة في %APPDATA% للاستخدام مستقبلاً."
    } else {
        "Uninstall BambuStudio-Arabic from '$d'?`n• Tracked add-on files and verified legacy localization leftovers will be removed, and verified backups plus your original language will be restored.`n• Saved preferences in %APPDATA% remain intact for future installs."
    }
    if ([System.Windows.Forms.MessageBox]::Show($qUninst, "BambuStudio-Arabic", "YesNo", "Question") -ne "Yes") { return }

    function Invoke-GuiUninstallAttempt {
        param([bool]$ForceClean = $false)
        $needsAdmin = Test-DirNeedsAdmin $d
        if ($needsAdmin -and -not (Test-IsAdmin)) {
            $argsU = @("-BambuDir", "`"$d`"", "-Silent", "-Uninstall")
            if ($ForceClean) { $argsU += "-Force" }
            $rc = Run-ElevatedAction -ExtraArgs $argsU
            if ($rc -ne 0) { throw "Uninstaller exited with code $rc" }
            Restore-BambuLanguageConf
        } else {
            Invoke-UninstallCore -TargetDir $d -Force:$ForceClean
        }
    }

    Start-InstallerOperation
    try {
        Report-InstallProgress 10 'Restoring verified backups and removing localization files...' 'جارٍ استعادة النسخ الموثوقة وإزالة ملفات التعريب...'
        $forcedClean = $false
        try {
            Invoke-GuiUninstallAttempt -ForceClean $false
        } catch {
            $errText = $_.Exception.Message
            if (-not (Test-IsBackupOrVerificationFailure $errText)) { throw }
            $qForceUninst = if ($uiLang -eq "ar") {
                "تعذّرت الإزالة القياسية بسبب تلف سجل الاسترجاع أو عدم تطابق النسخ الاحتياطية:`n`n$errText`n`nهل تريد فرض التنظيف لإزالة جميع ملفات التعريب المكتشفة؟"
            } else {
                "Standard uninstall stopped because the recovery manifest or backups are corrupted:`n`n$errText`n`nForce cleanup and remove all detected localization files?"
            }
            if ([System.Windows.Forms.MessageBox]::Show($form, $qForceUninst, "BambuStudio-Arabic", "YesNo", "Warning") -ne "Yes") {
                Refresh-Status
                return
            }
            Invoke-GuiUninstallAttempt -ForceClean $true
            $forcedClean = $true
        }
        $remaining = Test-Path -LiteralPath (Get-ManifestPath $d)
        if (-not $forcedClean -and $remaining) {
            $qRem = if ($uiLang -eq "ar") {
                "انتهت الإزالة القياسية مع بقاء ملفات أو نسخ احتياطية متعارضة مسجّلة في arabic_manifest.json.`nهل تريد فرض تنظيف الملفات المتبقية وتصفير السجل؟"
            } else {
                "Standard uninstall left conflicting backups or changed files recorded in arabic_manifest.json.`nForce clean remaining localization records and backups?"
            }
            if ([System.Windows.Forms.MessageBox]::Show($form, $qRem, "BambuStudio-Arabic", "YesNo", "Warning") -eq "Yes") {
                Invoke-GuiUninstallAttempt -ForceClean $true
                $forcedClean = $true
            }
        }
        Report-InstallProgress 100 'Operation completed.' 'اكتملت العملية.'
        Refresh-Status
        $remaining = Test-Path -LiteralPath (Get-ManifestPath $d)
        $okMsg = if ($remaining) {
            if ($uiLang -eq "ar") { "انتهت الإزالة مع الاحتفاظ بملفات تغيّرت أو نسخ تحتاج مراجعة. راجع التشخيص و arabic_manifest.json." } else { "Uninstall finished with changed files or backups preserved for review. See diagnostics and arabic_manifest.json." }
        } elseif ($forcedClean) {
            if ($uiLang -eq "ar") { "تم فرض التنظيف وإزالة جميع ملفات التعريب وبقاياها واستعادة اللغة السابقة." } else { "Forced cleanup removed all detected localization files and restored previous language." }
        } elseif ($uiLang -eq "ar") { "تمت إزالة ملفات الإضافة وإزالة البقايا القديمة واستعادة النسخ الموثوقة واللغة السابقة." } else { "Tracked and outdated localization files removed; verified backups and previous language restored." }
        [System.Windows.Forms.MessageBox]::Show($okMsg, "BambuStudio-Arabic", "OK", "Information") | Out-Null
    } catch {
        Report-InstallProgress 0 'Operation failed or was cancelled; see details.' 'فشلت العملية أو أُلغيت؛ راجع التفاصيل.'
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Error", "OK", "Error") | Out-Null
    } finally { Finish-InstallerOperation }
})

$btnLaunch.Add_Click({
    $d = $txtPath.Text.Trim()
    $exe = Join-Path $d "bambu-studio.exe"
    if (Test-Path $exe) {
        Start-Process $exe
    }
})

Apply-UiStrings
[void]$form.ShowDialog()
