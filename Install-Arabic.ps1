param(
    [string]$BambuDir = "",
    [switch]$Silent,
    [switch]$Uninstall,
    [switch]$ConfigOnly,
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
    [string]$SafeModeNoDll = ""
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot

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
    try { Unblock-File -Path $Path -ErrorAction SilentlyContinue } catch {}
    try { Remove-Item -Path $Path -Stream "Zone.Identifier" -Force -ErrorAction SilentlyContinue } catch {}
}

$sacState           = Get-SmartAppControlState
$bSetLanguageConfig = Convert-ToBool $SetLanguageConfig $true
$bWebRtl            = Convert-ToBool $WebRtl $true
$bBidiShaping       = Convert-ToBool $BidiShaping $true
$bHmsFallback       = Convert-ToBool $HmsFallback $true
$bEnableLogging     = Convert-ToBool $EnableLogging $false
$bAddonEnabled      = Convert-ToBool $AddonEnabled $true
$bSafeModeNoDll     = if ([string]::IsNullOrWhiteSpace($SafeModeNoDll)) { ($sacState -eq 1) } else { Convert-ToBool $SafeModeNoDll $false }

# Strip Mark-of-the-Web (Zone.Identifier) from downloaded payload files automatically
if ($Root -and (Test-Path $Root)) {
    Get-ChildItem -Path $Root -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
        Unblock-PathSafe $_.FullName
    }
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
    $content = @(
        "# BambuStudio-Arabic User Preferences"
        "enabled=$(if ($Enabled) { 1 } else { 0 })"
        "logging=$(if ($Logging) { 1 } else { 0 })"
        "bidi_shaping=$(if ($Bidi) { 1 } else { 0 })"
        "font_scale=$scaleStr"
        "font_regular=$FontReg"
        "font_bold=$FontBold"
        "web_rtl=$(if ($RtlWeb) { 1 } else { 0 })"
        "safe_mode_nodll=$(if ($SafeNoDll) { 1 } else { 0 })"
    ) -join "`r`n"
    [System.IO.File]::WriteAllText($IniPath, $content + "`r`n", [System.Text.UTF8Encoding]::new($false))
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

function Get-BambuConfPath {
    return (Join-Path $env:APPDATA "BambuStudio\BambuStudio.conf")
}

function Set-BambuLanguageConf {
    param([bool]$UseArabic = $true, [string]$LangCode = "")
    if (-not $UseArabic) { return }
    $confPath = Get-BambuConfPath
    if (-not (Test-Path $confPath)) { return }

    $raw = Get-Content -Raw -Encoding UTF8 $confPath
    $langStatePath = "$confPath.pre_arabic_lang"
    $bak = "$confPath.pre_arabic_bak"
    if ($raw -match '"language"\s*:\s*"([^"]*)"') {
        $curLang = $Matches[1]
        if (-not (Test-Path $langStatePath) -and $curLang -and $curLang -ne "ar" -and $curLang -notmatch '^ar_') {
            [System.IO.File]::WriteAllText($langStatePath, $curLang, [System.Text.UTF8Encoding]::new($false))
        }
    }
    if (-not (Test-Path $bak)) { Copy-Item $confPath $bak }

    $targetLang = if ($LangCode) { $LangCode } else { "ar" }
    if ($raw -match '"language"\s*:\s*"[^"]*"') {
        $newRaw = [regex]::Replace($raw, '"language"\s*:\s*"[^"]*"', "`"language`": `"$targetLang`"", 1)
        [System.IO.File]::WriteAllText($confPath, $newRaw, [System.Text.UTF8Encoding]::new($false))
    }
}

function Restore-BambuLanguageConf {
    $confPath = Get-BambuConfPath
    if (-not (Test-Path $confPath)) { return }
    $langStatePath = "$confPath.pre_arabic_lang"
    $bak = "$confPath.pre_arabic_bak"

    $origLang = ""
    if (Test-Path $langStatePath) {
        $origLang = (Get-Content -Raw -Encoding UTF8 $langStatePath).Trim()
    } elseif (Test-Path $bak) {
        $bakRaw = Get-Content -Raw -Encoding UTF8 $bak
        if ($bakRaw -match '"language"\s*:\s*"([^"]*)"') {
            $cand = $Matches[1]
            if ($cand -and $cand -ne "ar" -and $cand -notmatch '^ar_') { $origLang = $cand }
        }
    }

    $raw = Get-Content -Raw -Encoding UTF8 $confPath
    if ($raw -match '"language"\s*:\s*"([^"]*)"') {
        $curLang = $Matches[1]
        $isArabicSlot = ($curLang -eq "ar" -or $curLang -match '^ar_' -or $curLang -eq "tr_TR" -or $curLang -eq "tr")
        if ($origLang) {
            if ($isArabicSlot) {
                $newRaw = [regex]::Replace($raw, '"language"\s*:\s*"[^"]*"', "`"language`": `"$origLang`"", 1)
                [System.IO.File]::WriteAllText($confPath, $newRaw, [System.Text.UTF8Encoding]::new($false))
            }
        } elseif ($isArabicSlot) {
            $newRaw = [regex]::Replace($raw, '"language"\s*:\s*"[^"]*"', '"language": "en_GB"', 1)
            [System.IO.File]::WriteAllText($confPath, $newRaw, [System.Text.UTF8Encoding]::new($false))
        }
    }
    Remove-Item -Force -ErrorAction SilentlyContinue $langStatePath, $bak
}

function Read-ImGuiAsciiSet {
    $p = Resolve-PayloadPath @("translations\imgui_ascii_keys.json", "imgui_ascii_keys.json")
    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    if ($p) {
        try {
            $arr = (Get-Content -Raw -Encoding UTF8 $p) | ConvertFrom-Json
            foreach ($s in $arr) {
                if ($s) { [void]$set.Add([string]$s) }
            }
        } catch {}
    }
    return $set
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
    [System.IO.File]::WriteAllText($Path, $json + "`r`n", [System.Text.UTF8Encoding]::new($false))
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
        } elseif ($hasKeepEn -and $KeepEnglishKeys.Contains($utf8.GetString($raw, $oPtr, $oLen))) {
            # Safe Mode (No DLL): keep ImGui-only strings in English so Dear ImGui never renders '????'
            $transBlobs[$i] = $ob
            $changedEntries++
        } else {
            $tStr = $utf8.GetString($raw, $tPtr, $tLen)
            $hasScoped = ($Replacer -and $Replacer.Scoped -and $Replacer.Scoped.Count -gt 0)
            if (($rx -or $hasScoped) -and $tStr -match "[\u0621-\u064A]") {
                $newStr = $tStr
                if ($rx) {
                    $newStr = $rx.Replace($newStr, $eval)
                }
                if ($hasScoped) {
                    $origStr = $utf8.GetString($raw, $oPtr, $oLen)
                    foreach ($sc in $Replacer.Scoped) {
                        if ($sc.WhenRx.IsMatch($origStr)) {
                            $newStr = $sc.RuleRx.Replace($newStr, $sc.Eval)
                        }
                    }
                }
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

function Get-FileSha256 {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return "" }
    return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

function Get-BambuAppVersion {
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

function Test-IsOurHookDll {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return $false }
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $sig = [System.Text.Encoding]::ASCII.GetBytes("BambuStudio-Arabic runtime hook")
        if ($bytes.Length -lt $sig.Length) { return $false }
        $hay = [System.Text.Encoding]::ASCII.GetString($bytes)
        return $hay.Contains("BambuStudio-Arabic runtime hook")
    } catch {
        return $false
    }
}

function Get-ManifestPath {
    param([string]$TargetDir)
    return (Join-Path $TargetDir "arabic_manifest.json")
}

function Convert-PsObjToHashtable {
    param($Obj)
    $ht = @{}
    if ($null -eq $Obj) { return $ht }
    foreach ($p in $Obj.PSObject.Properties) {
        $ht[$p.Name] = $p.Value
    }
    return $ht
}

function Read-InstallManifest {
    param([string]$TargetDir)
    $mPath = Get-ManifestPath $TargetDir
    $m = @{
        schema_version = 1
        addon_version  = "1.3.4"
        bambu_version  = ""
        mode           = ""
        created_files  = @{}
        modified_files = @{}
    }
    if (Test-Path $mPath) {
        try {
            $raw = (Get-Content -Raw -Encoding UTF8 $mPath) | ConvertFrom-Json
            if ($raw.bambu_version) { $m.bambu_version = [string]$raw.bambu_version }
            if ($raw.mode)          { $m.mode = [string]$raw.mode }
            if ($raw.created_files) { $m.created_files = Convert-PsObjToHashtable $raw.created_files }
            if ($raw.modified_files) {
                $modHt = @{}
                foreach ($p in $raw.modified_files.PSObject.Properties) {
                    $modHt[$p.Name] = Convert-PsObjToHashtable $p.Value
                }
                $m.modified_files = $modHt
            }
        } catch {}
    }
    return $m
}

function Write-InstallManifest {
    param([string]$TargetDir, [hashtable]$Manifest)
    $mPath = Get-ManifestPath $TargetDir
    $json = $Manifest | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText($mPath, $json + "`r`n", [System.Text.UTF8Encoding]::new($false))
}

function Remove-OwnedFileIfSafe {
    param(
        [string]$TargetDir,
        [string]$RelPath,
        [hashtable]$Manifest,
        [bool]$RequireHashMatch = $false,
        [bool]$AllowHookSignature = $false
    )
    $full = Join-Path $TargetDir $RelPath
    if (-not (Test-Path $full)) {
        if ($Manifest.created_files.ContainsKey($RelPath)) { $Manifest.created_files.Remove($RelPath) }
        return
    }
    $owned = $false
    if ($Manifest.created_files.ContainsKey($RelPath)) {
        if ($RequireHashMatch) {
            $recHash = [string]$Manifest.created_files[$RelPath]
            $curHash = Get-FileSha256 $full
            if ($recHash -and $curHash -eq $recHash) { $owned = $true }
        } else {
            $owned = $true
        }
    } elseif ($AllowHookSignature -and (Test-IsOurHookDll $full)) {
        $owned = $true
    }
    if ($owned) {
        Remove-Item -Force -ErrorAction SilentlyContinue $full
        if ($Manifest.created_files.ContainsKey($RelPath)) { $Manifest.created_files.Remove($RelPath) }
    }
}

function Prepare-ModifiedFileBackup {
    param(
        [string]$TargetDir,
        [string]$RelPath,
        [string]$BackupSuffix,
        [hashtable]$Manifest,
        [string]$BambuVersion,
        [bool]$IsMarkerFile = $false
    )
    $target = Join-Path $TargetDir $RelPath
    $bak = "$target$BackupSuffix"
    $res = @{ target = $target; bak = $bak; existed = $false; backup_rel = ($RelPath + $BackupSuffix); backup_sha = "" }
    if (-not (Test-Path $target)) { return $res }

    $res.existed = $true
    $curSha = Get-FileSha256 $target
    $prev = if ($Manifest.modified_files.ContainsKey($RelPath)) { $Manifest.modified_files[$RelPath] } else { $null }

    $isOurPrevPatch = $false
    if ($prev -and $prev.patched_sha256 -and ($curSha -eq [string]$prev.patched_sha256)) {
        $isOurPrevPatch = $true
    } elseif (-not $prev -and $IsMarkerFile) {
        $raw = Get-Content -Raw -Encoding UTF8 $target
        if ($raw -match 'BEGIN_BAMBU_ARABIC') { $isOurPrevPatch = $true }
    }

    if (-not $isOurPrevPatch -or -not (Test-Path $bak)) {
        Copy-Item -Force $target $bak
        $res.backup_sha = Get-FileSha256 $bak
    } else {
        $res.backup_sha = if ($prev -and $prev.backup_sha256) { [string]$prev.backup_sha256 } else { Get-FileSha256 $bak }
    }
    return $res
}

function Restore-ModifiedFileBackup {
    param(
        [string]$TargetDir,
        [string]$RelPath,
        [string]$BackupSuffix,
        [hashtable]$Manifest,
        [string]$CurrentBambuVersion,
        [bool]$StripMarkersFallback = $false
    )
    $target = Join-Path $TargetDir $RelPath
    $bak = "$target$BackupSuffix"
    $prev = if ($Manifest.modified_files.ContainsKey($RelPath)) { $Manifest.modified_files[$RelPath] } else { $null }

    if (Test-Path $bak) {
        $shouldRestore = $false
        if (Test-Path $target) {
            $curSha = Get-FileSha256 $target
            if ($prev -and $prev.patched_sha256) {
                $samePatch = ($curSha -eq [string]$prev.patched_sha256)
                $sameVer = (-not $prev.bambu_version -or $prev.bambu_version -eq "unknown" -or $CurrentBambuVersion -eq [string]$prev.bambu_version)
                if ($samePatch -and $sameVer) { $shouldRestore = $true }
            } elseif ($StripMarkersFallback) {
                $raw = Get-Content -Raw -Encoding UTF8 $target
                if ($raw -match 'BEGIN_BAMBU_ARABIC') { $shouldRestore = $true }
            }
        }
        if ($shouldRestore) {
            Move-Item -Force $bak $target
        } else {
            if ($StripMarkersFallback -and (Test-Path $target)) {
                $raw = Get-Content -Raw -Encoding UTF8 $target
                $ms = "// BEGIN_BAMBU_ARABIC"; $me = "// END_BAMBU_ARABIC"
                if ($raw -match "(?s)$([regex]::Escape($ms)).*?$([regex]::Escape($me))") {
                    $cleaned = ($raw -replace "(?s)\s*$([regex]::Escape($ms)).*?$([regex]::Escape($me))\s*", "`n").TrimEnd()
                    [System.IO.File]::WriteAllText($target, $cleaned + "`n", [System.Text.UTF8Encoding]::new($false))
                }
            }
            Remove-Item -Force -ErrorAction SilentlyContinue $bak
        }
        if ($Manifest.modified_files.ContainsKey($RelPath)) { $Manifest.modified_files.Remove($RelPath) }
    } elseif ($Manifest.created_files.ContainsKey($RelPath)) {
        Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath $RelPath -Manifest $Manifest -RequireHashMatch $true
    }
}

function Test-BambuRunningInDir {
    param([string]$TargetDir)
    if (-not $TargetDir) { return $false }
    $exeFile = Join-Path $TargetDir "bambu-studio.exe"
    if ((Test-Path $exeFile) -and ((Get-Item $exeFile).Length -lt 1024)) { return $false }
    $normTarget = [System.IO.Path]::GetFullPath($TargetDir).TrimEnd('\')
    foreach ($p in (Get-Process -Name "bambu-studio" -ErrorAction SilentlyContinue)) {
        try {
            $exePath = $p.Path
            if (-not $exePath) { return $true }
            $procDir = [System.IO.Path]::GetFullPath((Split-Path -Parent $exePath)).TrimEnd('\')
            if ($procDir -ieq $normTarget) { return $true }
        } catch {
            return $true
        }
    }
    return $false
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
        [bool]$UseSafeNoDll = $false
    )

    if (-not $TargetDir -or -not (Test-Path (Join-Path $TargetDir "bambu-studio.exe"))) {
        throw "Bambu Studio installation was not found at '$TargetDir'."
    }
    if (Test-BambuRunningInDir $TargetDir) {
        throw "Bambu Studio is currently running. Please close it before installing."
    }

    $dllSrc = Resolve-PayloadPath @("runtime_hook\build\dbgeng.dll", "dbgeng.dll")
    $moSrc  = Resolve-PayloadPath @("translations\BambuStudio.mo", "BambuStudio.mo")
    $fontsSrc = Resolve-PayloadPath @("assets\fonts", "fonts")
    $webJson  = Resolve-PayloadPath @("translations\web_text_ar.json", "web_text_ar.json")
    $devJson  = Resolve-PayloadPath @("translations\device_page_html_ar.json", "device_page_html_ar.json")

    if (-not $moSrc -or (-not $UseSafeNoDll -and -not $dllSrc)) {
        throw "Required package files (dbgeng.dll / BambuStudio.mo) were not found in '$Root'."
    }

    $bambuVersion = Get-BambuAppVersion -TargetDir $TargetDir
    $manifest = Read-InstallManifest -TargetDir $TargetDir
    $manifest.bambu_version = $bambuVersion
    $manifest.mode = if ($UseSafeNoDll) { "safe_nodll" } else { "full" }

    $glossaryData = Read-GlossaryData
    $userKw = Read-UserKeywords -Path $KwJsonPath
    $kwReplacer = Build-KeywordReplacer -Glossary $glossaryData -Choices $userKw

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
        Copy-Item -Force $dllSrc $dstDll
        Unblock-PathSafe $dstDll
        if (-not (Test-Path $dstDll)) {
            throw "dbgeng.dll was removed immediately after copying (likely by Antivirus / Windows Defender). Please enable Safe Mode (No DLL) or add an exclusion for '$TargetDir'."
        }
        $manifest.created_files["dbgeng.dll"] = Get-FileSha256 $dstDll
    }

    # 2. Arabic .mo catalog (compiled with user keyword preferences)
    $i18nArRel = "resources\i18n\ar\BambuStudio.mo"
    $i18nAr = Join-Path $TargetDir "resources\i18n\ar"
    New-Item -ItemType Directory -Force -Path $i18nAr | Out-Null
    $arMoPath = Join-Path $TargetDir $i18nArRel
    [void](Export-CustomizedMo -SrcMo $moSrc -DstMo $arMoPath -Replacer $kwReplacer)
    $manifest.created_files[$i18nArRel] = Get-FileSha256 $arMoPath

    $trMoRel = "resources\i18n\tr\BambuStudio.mo"
    $i18nTrMo = Join-Path $TargetDir $trMoRel
    if ($UseSafeNoDll) {
        $trBakInfo = Prepare-ModifiedFileBackup -TargetDir $TargetDir -RelPath $trMoRel -BackupSuffix ".pre_arabic_bak" -Manifest $manifest -BambuVersion $bambuVersion
        $imguiSet = Read-ImGuiAsciiSet
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $i18nTrMo) | Out-Null
        [void](Export-CustomizedMo -SrcMo $moSrc -DstMo $i18nTrMo -Replacer $kwReplacer -KeepEnglishKeys $imguiSet)
        if ($trBakInfo.existed) {
            $manifest.modified_files[$trMoRel] = @{
                backup_rel     = $trBakInfo.backup_rel
                backup_sha256  = $trBakInfo.backup_sha
                patched_sha256 = Get-FileSha256 $i18nTrMo
                bambu_version  = $bambuVersion
            }
        } else {
            $manifest.created_files[$trMoRel] = Get-FileSha256 $i18nTrMo
        }
    } else {
        Restore-ModifiedFileBackup -TargetDir $TargetDir -RelPath $trMoRel -BackupSuffix ".pre_arabic_bak" -Manifest $manifest -CurrentBambuVersion $bambuVersion
    }

    # 3. Bundled Arabic fonts
    if ($fontsSrc) {
        $targetFonts = Join-Path $TargetDir "resources\fonts"
        New-Item -ItemType Directory -Force -Path $targetFonts | Out-Null
        foreach ($fn in @("NotoSansArabic-Regular.ttf", "NotoSansArabic-Bold.ttf")) {
            $fp = Join-Path $fontsSrc $fn
            if (Test-Path $fp) {
                $relFont = "resources\fonts\$fn"
                $dstFont = Join-Path $targetFonts $fn
                Copy-Item -Force $fp $dstFont
                $manifest.created_files[$relFont] = Get-FileSha256 $dstFont
            }
        }
    }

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
            [System.IO.File]::WriteAllText($textJs, ($content.TrimEnd() + "`n" + $inject), [System.Text.UTF8Encoding]::new($false))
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
                [System.IO.File]::WriteAllText($outPath, $jsBody, [System.Text.UTF8Encoding]::new($false))
                $manifest.created_files[$relLoc] = Get-FileSha256 $outPath
            }
            $trDevRel = "resources\web\device_page_html\locales\tr_TR.js"
            $trDev = Join-Path $TargetDir $trDevRel
            if ($UseSafeNoDll) {
                $trDevBakInfo = Prepare-ModifiedFileBackup -TargetDir $TargetDir -RelPath $trDevRel -BackupSuffix ".pre_arabic_bak" -Manifest $manifest -BambuVersion $bambuVersion
                $jsBody = "// Generated by BambuStudio-Arabic (Safe Mode).`nwindow.BBL.i18n.register(`"tr_TR`", $devRaw);`n"
                [System.IO.File]::WriteAllText($trDev, $jsBody, [System.Text.UTF8Encoding]::new($false))
                if ($trDevBakInfo.existed) {
                    $manifest.modified_files[$trDevRel] = @{
                        backup_rel     = $trDevBakInfo.backup_rel
                        backup_sha256  = $trDevBakInfo.backup_sha
                        patched_sha256 = Get-FileSha256 $trDev
                        bambu_version  = $bambuVersion
                    }
                } else {
                    $manifest.created_files[$trDevRel] = Get-FileSha256 $trDev
                }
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
            [System.IO.File]::WriteAllText($devI18nJs, ($c.TrimEnd() + "`n" + $rtlHook), [System.Text.UTF8Encoding]::new($false))
            $manifest.modified_files[$devI18nRel] = @{
                backup_rel     = $bakInfo.backup_rel
                backup_sha256  = $bakInfo.backup_sha
                patched_sha256 = Get-FileSha256 $devI18nJs
                bambu_version  = $bambuVersion
            }
        }
    }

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
                [System.IO.File]::WriteAllText($dst, $patched, [System.Text.UTF8Encoding]::new($false))
                $manifest.created_files[$dstRel] = Get-FileSha256 $dst
            }
            $trName = $_.Name -replace "^hms_en_", "hms_tr_"
            $trRel = "resources\hms\$trName"
            $dstTr = Join-Path $TargetDir $trRel
            if ($UseSafeNoDll) {
                if (-not (Test-Path $dstTr) -or $manifest.created_files.ContainsKey($trRel)) {
                    $raw = Get-Content -Raw -Encoding UTF8 $_.FullName
                    $patched = $raw -replace '"en"\s*:\s*\{', '"tr":{'
                    [System.IO.File]::WriteAllText($dstTr, $patched, [System.Text.UTF8Encoding]::new($false))
                    $manifest.created_files[$trRel] = Get-FileSha256 $dstTr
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

    # 6. System-wide defaults in <BambuDir>\bambu_arabic.ini + per-user preferences in %APPDATA%
    $pair = Get-FontPairForPreset -Preset $Preset -CustReg $CustReg -CustBold $CustBold
    $iniPath = Join-Path $TargetDir "bambu_arabic.ini"
    Write-AddonIniToPath -IniPath $iniPath -Enabled $UseEnabled -Logging $UseLog -Bidi $UseBidi -Scale $Scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $UseWebRtl -SafeNoDll $UseSafeNoDll
    $manifest.created_files["bambu_arabic.ini"] = Get-FileSha256 $iniPath
    Write-AddonIni -Enabled $UseEnabled -Logging $UseLog -Bidi $UseBidi -Scale $Scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $UseWebRtl -SafeNoDll $UseSafeNoDll
    Write-InstallManifest -TargetDir $TargetDir -Manifest $manifest

    if ($UseArConf) {
        $confLang = if ($UseSafeNoDll) { "tr_TR" } else { "ar" }
        Set-BambuLanguageConf -UseArabic $true -LangCode $confLang
    }
}

function Invoke-UninstallCore {
    param([string]$TargetDir)
    if (-not $TargetDir -or -not (Test-Path (Join-Path $TargetDir "bambu-studio.exe"))) {
        throw "Bambu Studio not found at '$TargetDir'."
    }
    if (Test-BambuRunningInDir $TargetDir) {
        throw "Bambu Studio is currently running. Please close it before uninstalling."
    }

    $bambuVersion = Get-BambuAppVersion -TargetDir $TargetDir
    $manifest = Read-InstallManifest -TargetDir $TargetDir

    # Remove only hook DLLs we own (manifest or verified signature), never arbitrary unrelated DLLs
    Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath "version.dll" -Manifest $manifest -AllowHookSignature $true
    Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath "dbgeng.dll"  -Manifest $manifest -AllowHookSignature $true
    Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "bambu_arabic.ini")
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "resources\i18n\ar")
    Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "resources\fonts\NotoSansArabic-Regular.ttf")
    Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $TargetDir "resources\fonts\NotoSansArabic-Bold.ttf")

    Restore-ModifiedFileBackup -TargetDir $TargetDir -RelPath "resources\i18n\tr\BambuStudio.mo" -BackupSuffix ".pre_arabic_bak" -Manifest $manifest -CurrentBambuVersion $bambuVersion
    Restore-ModifiedFileBackup -TargetDir $TargetDir -RelPath "resources\web\data\text.js" -BackupSuffix ".bak" -Manifest $manifest -CurrentBambuVersion $bambuVersion -StripMarkersFallback $true
    Restore-ModifiedFileBackup -TargetDir $TargetDir -RelPath "resources\web\device_page_html\js\i18n.js" -BackupSuffix ".bak" -Manifest $manifest -CurrentBambuVersion $bambuVersion -StripMarkersFallback $true
    Restore-ModifiedFileBackup -TargetDir $TargetDir -RelPath "resources\web\device_page_html\locales\tr_TR.js" -BackupSuffix ".pre_arabic_bak" -Manifest $manifest -CurrentBambuVersion $bambuVersion

    $devLocales = Join-Path $TargetDir "resources\web\device_page_html\locales"
    Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $devLocales "ar.js"), (Join-Path $devLocales "ar_SA.js")

    $hmsDir = Join-Path $TargetDir "resources\hms"
    if (Test-Path $hmsDir) {
        Get-ChildItem $hmsDir -Filter "hms_ar_*.json" | Remove-Item -Force -ErrorAction SilentlyContinue
        foreach ($k in @($manifest.created_files.Keys)) {
            if ($k -like "resources\hms\hms_tr_*.json") {
                Remove-OwnedFileIfSafe -TargetDir $TargetDir -RelPath $k -Manifest $manifest -RequireHashMatch $true
            }
        }
    }

    Remove-Item -Force -ErrorAction SilentlyContinue (Get-ManifestPath $TargetDir)
    Restore-BambuLanguageConf
}

function Run-ElevatedAction {
    param([string[]]$ExtraArgs)
    $argParts = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"") + $ExtraArgs
    $proc = Start-Process powershell.exe -Verb RunAs -ArgumentList ($argParts -join " ") -PassThru -Wait
    return $proc.ExitCode
}

# --- Headless / Silent / Elevated Execution Path ---
$detectedDir = Find-BambuDir -Hint $BambuDir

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
            Restore-BambuLanguageConf
        } else {
            $pair = Get-FontPairForPreset -Preset $FontPreset -CustReg $CustomFontRegular -CustBold $CustomFontBold
            Write-AddonIni -Enabled $bAddonEnabled -Logging $bEnableLogging -Bidi $bBidiShaping -Scale $FontScale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $bWebRtl -SafeNoDll $bSafeModeNoDll
            $confLang = if ($bSafeModeNoDll) { "tr_TR" } else { "ar" }
            if ($bSetLanguageConfig) { Set-BambuLanguageConf -UseArabic $true -LangCode $confLang }
        }
        $fwd = @("-BambuDir", "`"$detectedDir`"", "-Silent")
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
        exit (Run-ElevatedAction -ExtraArgs $fwd)
    }

    if ($Uninstall) {
        Invoke-UninstallCore -TargetDir $detectedDir
        Write-Host "BambuStudio-Arabic uninstalled cleanly from $detectedDir" -ForegroundColor Green
    } else {
        Invoke-InstallCore -TargetDir $detectedDir -Preset $FontPreset -CustReg $CustomFontRegular -CustBold $CustomFontBold `
            -Scale $FontScale -UseArConf $bSetLanguageConfig -UseWebRtl $bWebRtl -UseBidi $bBidiShaping `
            -UseHms $bHmsFallback -UseLog $bEnableLogging -UseEnabled $bAddonEnabled -KwJsonPath $KeywordsFile -UseSafeNoDll $bSafeModeNoDll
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
$form.Size = New-Object System.Drawing.Size(690, 698)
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
$tabs.Size = New-Object System.Drawing.Size(640, 494)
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

# --- TAB 1: Installation Folder & Font Preferences ---
$grpPath = New-Object System.Windows.Forms.GroupBox
$grpPath.Location = New-Object System.Drawing.Point(10, 8)
$grpPath.Size = New-Object System.Drawing.Size(602, 124)
$grpPath.ForeColor = $fgText
$tabGeneral.Controls.Add($grpPath)

$txtPath = New-Object System.Windows.Forms.TextBox
$txtPath.Location = New-Object System.Drawing.Point(16, 24)
$txtPath.Size = New-Object System.Drawing.Size(467, 25)
$txtPath.BackColor = $cardBg
$txtPath.ForeColor = $fgText
$txtPath.Text = $detectedDir
$grpPath.Controls.Add($txtPath)

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Location = New-Object System.Drawing.Point(492, 22)
$btnBrowse.Size = New-Object System.Drawing.Size(94, 27)
$btnBrowse.FlatStyle = "Flat"
$btnBrowse.BackColor = $btnGray
$grpPath.Controls.Add($btnBrowse)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(16, 56)
$lblStatus.Size = New-Object System.Drawing.Size(412, 58)
$lblStatus.ForeColor = $fgMuted
$grpPath.Controls.Add($lblStatus)

$btnKillApp = New-Object System.Windows.Forms.Button
$btnKillApp.Location = New-Object System.Drawing.Point(438, 60)
$btnKillApp.Size = New-Object System.Drawing.Size(148, 28)
$btnKillApp.FlatStyle = "Flat"
$btnKillApp.BackColor = $btnRed
$btnKillApp.Visible = $false
$grpPath.Controls.Add($btnKillApp)

$grpPrefs = New-Object System.Windows.Forms.GroupBox
$grpPrefs.Location = New-Object System.Drawing.Point(10, 140)
$grpPrefs.Size = New-Object System.Drawing.Size(602, 294)
$grpPrefs.ForeColor = $fgText
$tabGeneral.Controls.Add($grpPrefs)

$lblFont = New-Object System.Windows.Forms.Label
$lblFont.Location = New-Object System.Drawing.Point(16, 26)
$lblFont.Size = New-Object System.Drawing.Size(210, 22)
$grpPrefs.Controls.Add($lblFont)

$cmbFont = New-Object System.Windows.Forms.ComboBox
$cmbFont.Location = New-Object System.Drawing.Point(232, 23)
$cmbFont.Size = New-Object System.Drawing.Size(242, 25)
$cmbFont.DropDownStyle = "DropDownList"
$cmbFont.BackColor = $cardBg
$cmbFont.ForeColor = $fgText
[void]$cmbFont.Items.AddRange(@(
    "SegoeUI (Default / Recommended)",
    "NotoSansArabic",
    "Tahoma (Classic)",
    "Arial",
    "Custom TTF..."
))
$cmbFont.SelectedIndex = 0
if ($curIni.font_regular -match "NotoSansArabic") { $cmbFont.SelectedIndex = 1 }
elseif ($curIni.font_regular -match "tahoma") { $cmbFont.SelectedIndex = 2 }
elseif ($curIni.font_regular -match "arial") { $cmbFont.SelectedIndex = 3 }
elseif ($curIni.font_regular -and $curIni.font_regular -notmatch "segoe") { $cmbFont.SelectedIndex = 4 }
$grpPrefs.Controls.Add($cmbFont)

$btnPickFont = New-Object System.Windows.Forms.Button
$btnPickFont.Location = New-Object System.Drawing.Point(482, 22)
$btnPickFont.Size = New-Object System.Drawing.Size(94, 26)
$btnPickFont.FlatStyle = "Flat"
$btnPickFont.BackColor = $btnGray
$btnPickFont.Text = "TTF..."
$btnPickFont.Enabled = ($cmbFont.SelectedIndex -eq 4)
$grpPrefs.Controls.Add($btnPickFont)

$script:pickedCustomTtf = if ($cmbFont.SelectedIndex -eq 4) { $curIni.font_regular } else { "" }

$cmbFont.Add_SelectedIndexChanged({
    $btnPickFont.Enabled = ($cmbFont.SelectedIndex -eq 4)
})

$btnPickFont.Add_Click({
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "TrueType Fonts (*.ttf)|*.ttf"
    $ofd.InitialDirectory = "$env:WINDIR\Fonts"
    if ($ofd.ShowDialog() -eq "OK") {
        $script:pickedCustomTtf = $ofd.FileName
        $lblCustomFontPath.Text = $ofd.FileName
    }
})

$lblCustomFontPath = New-Object System.Windows.Forms.Label
$lblCustomFontPath.Location = New-Object System.Drawing.Point(232, 50)
$lblCustomFontPath.Size = New-Object System.Drawing.Size(344, 16)
$lblCustomFontPath.ForeColor = $fgMuted
$lblCustomFontPath.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$lblCustomFontPath.Text = $script:pickedCustomTtf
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

$chkSetAr = New-Object System.Windows.Forms.CheckBox
$chkSetAr.Location = New-Object System.Drawing.Point(18, 102)
$chkSetAr.Size = New-Object System.Drawing.Size(565, 23)
$chkSetAr.Checked = $true
$grpPrefs.Controls.Add($chkSetAr)

$chkWebRtl = New-Object System.Windows.Forms.CheckBox
$chkWebRtl.Location = New-Object System.Drawing.Point(18, 128)
$chkWebRtl.Size = New-Object System.Drawing.Size(565, 23)
$chkWebRtl.Checked = $curIni.web_rtl
$grpPrefs.Controls.Add($chkWebRtl)

$chkBidi = New-Object System.Windows.Forms.CheckBox
$chkBidi.Location = New-Object System.Drawing.Point(18, 154)
$chkBidi.Size = New-Object System.Drawing.Size(565, 23)
$chkBidi.UseMnemonic = $false
$chkBidi.Checked = $curIni.bidi_shaping
$grpPrefs.Controls.Add($chkBidi)

$chkHms = New-Object System.Windows.Forms.CheckBox
$chkHms.Location = New-Object System.Drawing.Point(18, 180)
$chkHms.Size = New-Object System.Drawing.Size(565, 23)
$chkHms.Checked = $true
$grpPrefs.Controls.Add($chkHms)

$chkEnabled = New-Object System.Windows.Forms.CheckBox
$chkEnabled.Location = New-Object System.Drawing.Point(18, 206)
$chkEnabled.Size = New-Object System.Drawing.Size(565, 23)
$chkEnabled.Checked = $curIni.enabled
$grpPrefs.Controls.Add($chkEnabled)

$chkLog = New-Object System.Windows.Forms.CheckBox
$chkLog.Location = New-Object System.Drawing.Point(18, 232)
$chkLog.Size = New-Object System.Drawing.Size(565, 23)
$chkLog.Checked = $curIni.logging
$grpPrefs.Controls.Add($chkLog)

$chkSafeNoDll = New-Object System.Windows.Forms.CheckBox
$chkSafeNoDll.Location = New-Object System.Drawing.Point(18, 258)
$chkSafeNoDll.Size = New-Object System.Drawing.Size(565, 24)
$chkSafeNoDll.ForeColor = [System.Drawing.Color]::FromArgb(255, 214, 102)
$chkSafeNoDll.Checked = $curIni.safe_mode_nodll
$grpPrefs.Controls.Add($chkSafeNoDll)

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.AutoPopDelay = 12000
$toolTip.InitialDelay = 350
$toolTip.ReshowDelay = 200

function Sync-SafeModeControlStates {
    $isFull = -not $chkSafeNoDll.Checked
    $cmbFont.Enabled = $isFull
    $btnPickFont.Enabled = ($isFull -and ($cmbFont.SelectedIndex -eq 4))
    $cmbScale.Enabled = $isFull
    $chkBidi.Enabled = $isFull
    $chkEnabled.Enabled = $isFull
}

$script:TestedBambuVersions = @("02.09.01.70", "02.09.02.62", "02.09.02.63")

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
$pnlKwList.Size = New-Object System.Drawing.Size(612, 374)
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

# Bottom Action Buttons
$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Location = New-Object System.Drawing.Point(18, 574)
$btnInstall.Size = New-Object System.Drawing.Size(188, 38)
$btnInstall.FlatStyle = "Flat"
$btnInstall.BackColor = $accent
$btnInstall.ForeColor = [System.Drawing.Color]::White
$btnInstall.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($btnInstall)

$btnSavePrefs = New-Object System.Windows.Forms.Button
$btnSavePrefs.Location = New-Object System.Drawing.Point(214, 574)
$btnSavePrefs.Size = New-Object System.Drawing.Size(154, 38)
$btnSavePrefs.FlatStyle = "Flat"
$btnSavePrefs.BackColor = $btnGray
$form.Controls.Add($btnSavePrefs)

$btnUninstall = New-Object System.Windows.Forms.Button
$btnUninstall.Location = New-Object System.Drawing.Point(376, 574)
$btnUninstall.Size = New-Object System.Drawing.Size(136, 38)
$btnUninstall.FlatStyle = "Flat"
$btnUninstall.BackColor = $btnRed
$form.Controls.Add($btnUninstall)

$btnLaunch = New-Object System.Windows.Forms.Button
$btnLaunch.Location = New-Object System.Drawing.Point(520, 574)
$btnLaunch.Size = New-Object System.Drawing.Size(138, 38)
$btnLaunch.FlatStyle = "Flat"
$btnLaunch.BackColor = $btnGray
$form.Controls.Add($btnLaunch)

$lblFooter = New-Object System.Windows.Forms.Label
$lblFooter.Location = New-Object System.Drawing.Point(18, 620)
$lblFooter.Size = New-Object System.Drawing.Size(640, 32)
$lblFooter.ForeColor = $fgMuted
$lblFooter.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$form.Controls.Add($lblFooter)

function Refresh-Status {
    $d = $txtPath.Text.Trim()
    $exeOk = ($d -and (Test-Path (Join-Path $d "bambu-studio.exe")))
    $hookOk = ($d -and (Test-Path (Join-Path $d "dbgeng.dll")))
    $moOk = ($d -and (Test-Path (Join-Path $d "resources\i18n\ar\BambuStudio.mo")))
    $safeOk = ($d -and (-not $hookOk) -and ((Test-Path (Join-Path $d "resources\i18n\tr\BambuStudio.mo.pre_arabic_bak")) -or ((Test-Path (Join-Path $d "arabic_manifest.json")) -and ((Read-InstallManifest $d).mode -eq "safe_nodll"))))
    $running = [bool](Test-BambuRunningInDir $d)
    $btnKillApp.Visible = $running
    $sac = Get-SmartAppControlState
    $ver = if ($exeOk) { Get-BambuAppVersion $d } else { "" }
    $verTag = if ($ver -and $ver -ne "unknown") { " (v$ver)" } else { "" }
    $untested = ($exeOk -and $ver -and $ver -ne "unknown" -and ($script:TestedBambuVersions -notcontains $ver))

    if ($uiLang -eq "ar") {
        if (-not $exeOk) {
            $lblStatus.Text = "الحالة: لم يتم العثور على bambu-studio.exe في هذا المسار."
        } elseif ($hookOk -and $moOk) {
            $lblStatus.Text = "الحالة: التعريب الكامل مُثبّت وجاهز$verTag."
        } elseif ($safeOk) {
            $lblStatus.Text = "الحالة: التعريب مُثبّت بالوضع الآمن بدون DLL$verTag (عبر خانة Türkçe)."
        } else {
            $lblStatus.Text = "الحالة: تم العثور على Bambu Studio$verTag — التعريب غير مُثبّت بعد."
        }
        if ($untested) {
            $lblStatus.Text += "`r`nتنبيه: الإصدار $ver أحدث من آخر نسخة مختبرة (سيُعطّل الربط تلقائياً بأمان إذا تغيرت البنية)."
        } elseif ($sac -eq 1) {
            $lblStatus.Text += "`r`nتنبيه: Smart App Control مُفعّل — يُنصح بتفعيل الوضع الآمن لتجنّب 0xc0e90002."
        }
        if ($running) { $lblStatus.Text += "`r`nتنبيه: البرنامج يعمل حالياً من هذا المجلد — أغلقه قبل التثبيت." }
    } else {
        if (-not $exeOk) {
            $lblStatus.Text = "Status: bambu-studio.exe not found in selected folder."
        } elseif ($hookOk -and $moOk) {
            $lblStatus.Text = "Status: Full Arabic UI installed and ready$verTag."
        } elseif ($safeOk) {
            $lblStatus.Text = "Status: Arabic UI installed in Safe Mode (No DLL)$verTag (via Türkçe slot)."
        } else {
            $lblStatus.Text = "Status: Bambu Studio found$verTag — Arabic UI not installed yet."
        }
        if ($untested) {
            $lblStatus.Text += "`r`nNotice: Version $ver is newer than tested builds (runtime hooks decline safely if incompatible)."
        } elseif ($sac -eq 1) {
            $lblStatus.Text += "`r`nNotice: Smart App Control is ON — Safe Mode (No DLL) prevents 0xc0e90002."
        }
        if ($running) { $lblStatus.Text += "`r`nNote: Bambu Studio is running from this folder — close it before installing." }
    }
    Sync-SafeModeControlStates
}

function Apply-UiStrings {
    $rtlMode = if ($uiLang -eq "ar") { [System.Windows.Forms.RightToLeft]::Yes } else { [System.Windows.Forms.RightToLeft]::No }
    foreach ($ctrl in @($lblTitle, $lblSub, $lblStatus, $lblFont, $lblScale, $lblKwHint, $lblFooter, $chkSetAr, $chkWebRtl, $chkBidi, $chkHms, $chkEnabled, $chkLog, $chkSafeNoDll)) {
        $ctrl.RightToLeft = $rtlMode
    }
    $kwCount = if ($glossaryData -and $glossaryData.keywords) { $glossaryData.keywords.Count } else { 0 }
    if ($uiLang -eq "ar") {
        $form.Text = "تعريب Bambu Studio — المثبّت والتفضيلات"
        $lblTitle.Text = "تعريب برنامج Bambu Studio"
        $lblSub.Text = "واجهة عربية كاملة مع تخصيص الخط والمصطلحات (بدون تعديل الملفات التنفيذية)"
        $btnLangToggle.Text = "English"
        $tabGeneral.Text = "التثبيت والخطوط"
        $tabKeywords.Text = "مصطلحات الطباعة ($kwCount)"
        $grpPath.Text = "مجلد تثبيت Bambu Studio"
        $btnBrowse.Text = "استعراض..."
        $btnKillApp.Text = "إغلاق البرنامج"
        $grpPrefs.Text = "التخصيص وتفضيلات الخط"
        $lblFont.Text = "خط النوافذ العائمة والتنبيهات (3D):"
        $lblScale.Text = "حجم خط النوافذ والتنبيهات (3D):"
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
        $btnInstall.Text = "تثبيت / تحديث التعريب"
        $btnSavePrefs.Text = "حفظ التفضيلات فقط"
        $btnUninstall.Text = "إلغاء التثبيت"
        $btnLaunch.Text = "تشغيل البرنامج"
        $lblFooter.Text = "تُحفظ اختيارات الخط والمصطلحات تلقائياً في %APPDATA% وتُنشأ نسخ احتياطية آمنة عبر arabic_manifest.json."
        $toolTip.SetToolTip($cmbFont, "يحدد خط النوافذ العائمة والتلميحات ثلاثية الأبعاد (يعمل مع التثبيت الكامل بوجود dbgeng.dll)")
        $toolTip.SetToolTip($cmbScale, "تكبير/تصغير خط النوافذ والتلميحات داخل مساحة العمل 3D")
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
        $grpPath.Text = "Bambu Studio Installation Folder"
        $btnBrowse.Text = "Browse..."
        $btnKillApp.Text = "Close Bambu Studio"
        $grpPrefs.Text = "Font && Display Preferences"
        $lblFont.Text = "3D Overlays && Popup Font:"
        $lblScale.Text = "3D Overlays && Popup Scale:"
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
        $btnInstall.Text = "Install / Update"
        $btnSavePrefs.Text = "Save Preferences"
        $btnUninstall.Text = "Uninstall"
        $btnLaunch.Text = "Launch App"
        $lblFooter.Text = "Settings save to %APPDATA% and backups are tracked safely in arabic_manifest.json."
        $toolTip.SetToolTip($cmbFont, "Selects font for 3D ImGui tooltips and popups (Full Mode with dbgeng.dll only)")
        $toolTip.SetToolTip($cmbScale, "Scales 3D ImGui text size (75% - 160%)")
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
    switch ($cmbFont.SelectedIndex) {
        0 { return "SegoeUI" }
        1 { return "NotoSansArabic" }
        2 { return "Tahoma" }
        3 { return "Arial" }
        4 { return "Custom" }
    }
    return "SegoeUI"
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
    $preset = Get-SelectedPreset
    $scale = Get-SelectedScale
    if ($preset -eq "Custom" -and -not $script:pickedCustomTtf) {
        [System.Windows.Forms.MessageBox]::Show("Please pick a custom .ttf font file first.", "BambuStudio-Arabic")
        return
    }
    $pair = Get-FontPairForPreset -Preset $preset -CustReg $script:pickedCustomTtf -CustBold ""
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
            "Detected Bambu Studio version $bambuVer, which is newer than tested builds ($($script:TestedBambuVersions -join ', ')).`n`nNote: Runtime hooks validate pointers strictly and decline cleanly if internal structures changed.`nContinue installation?"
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

    $preset = Get-SelectedPreset
    $scale = Get-SelectedScale
    if ($preset -eq "Custom" -and -not $script:pickedCustomTtf) {
        [System.Windows.Forms.MessageBox]::Show("Please pick a custom .ttf font file first.", "BambuStudio-Arabic")
        return
    }

    try {
        $pair = Get-FontPairForPreset -Preset $preset -CustReg $script:pickedCustomTtf -CustBold ""
        Write-AddonIni -Enabled $chkEnabled.Checked -Logging $chkLog.Checked -Bidi $chkBidi.Checked `
            -Scale $scale -FontReg $pair[0] -FontBold $pair[1] -RtlWeb $chkWebRtl.Checked -SafeNoDll $chkSafeNoDll.Checked
        $savedKwPath = Save-UserKeywords -Choices (Get-GuiKeywordChoices)
        $confLang = if ($chkSafeNoDll.Checked) { "tr_TR" } else { "ar" }
        if ($chkSetAr.Checked) { Set-BambuLanguageConf -UseArabic $true -LangCode $confLang }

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
            if ($preset -eq "Custom" -and $script:pickedCustomTtf) {
                $fwd += @("-CustomFontRegular", "`"$($script:pickedCustomTtf)`"")
            }
            $rc = Run-ElevatedAction -ExtraArgs $fwd
            if ($rc -ne 0) { throw "Installer exited with code $rc" }
        } else {
            Invoke-InstallCore -TargetDir $d -Preset $preset -CustReg $script:pickedCustomTtf -CustBold "" `
                -Scale $scale -UseArConf $chkSetAr.Checked -UseWebRtl $chkWebRtl.Checked -UseBidi $chkBidi.Checked `
                -UseHms $chkHms.Checked -UseLog $chkLog.Checked -UseEnabled $chkEnabled.Checked -KwJsonPath $savedKwPath -UseSafeNoDll $chkSafeNoDll.Checked
        }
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
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Error", "OK", "Error") | Out-Null
    }
})

$btnUninstall.Add_Click({
    $d = $txtPath.Text.Trim()
    if (-not $d -or -not (Test-Path (Join-Path $d "bambu-studio.exe"))) { return }
    if (Test-BambuRunningInDir $d) {
        $err = if ($uiLang -eq "ar") { "برنامج Bambu Studio قيد التشغيل من هذا المجلد. أغلقه أولاً قبل الإزالة." } else { "Bambu Studio is running from this folder. Close it first before uninstalling." }
        [System.Windows.Forms.MessageBox]::Show($err, "BambuStudio-Arabic", "OK", "Warning") | Out-Null
        return
    }
    $qUninst = if ($uiLang -eq "ar") {
        "هل تريد بالتأكيد إزالة تعريب Bambu Studio؟`n• ستُحذف فقط ملفات الإضافة المسجّلة وتُستعاد ملفاتك ولغتك السابقة تلقائياً.`n• ستبقى اختياراتك للمصطلحات والخطوط محفوظة في %APPDATA% للاستخدام مستقبلاً."
    } else {
        "Uninstall BambuStudio-Arabic from '$d'?`n• Only files owned by this add-on will be removed, and verified backups plus your original language will be restored.`n• Saved preferences in %APPDATA% remain intact for future installs."
    }
    if ([System.Windows.Forms.MessageBox]::Show($qUninst, "BambuStudio-Arabic", "YesNo", "Question") -ne "Yes") { return }
    try {
        $needsAdmin = Test-DirNeedsAdmin $d
        if ($needsAdmin -and -not (Test-IsAdmin)) {
            $rc = Run-ElevatedAction -ExtraArgs @("-BambuDir", "`"$d`"", "-Silent", "-Uninstall")
            if ($rc -ne 0) { throw "Uninstaller exited with code $rc" }
        } else {
            Invoke-UninstallCore -TargetDir $d
        }
        Refresh-Status
        $okMsg = if ($uiLang -eq "ar") { "تمت إزالة التعريب واستعادة الملفات الأصلية ولغتك السابقة بنجاح." } else { "Arabic UI uninstalled, verified backups restored, and previous language setting recovered." }
        [System.Windows.Forms.MessageBox]::Show($okMsg, "BambuStudio-Arabic", "OK", "Information") | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Error", "OK", "Error") | Out-Null
    }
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
