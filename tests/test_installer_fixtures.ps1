$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $repoRoot "Install-Arabic.ps1"
$uninstaller = Join-Path $repoRoot "Uninstall-Arabic.ps1"

function New-MockBambuInstall {
    param([string]$Dir, [string]$TextJsBody, [string]$I18nBody, [string]$TrMoBody = "orig-tr-mo", [string]$TrDevBody = "orig-tr-dev")
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $Dir "bambu-studio.exe"), "MOCK-EXE", [System.Text.UTF8Encoding]::new($false))
    $webDir = Join-Path $Dir "resources\web\data"
    $devJsDir = Join-Path $Dir "resources\web\device_page_html\js"
    $devLocDir = Join-Path $Dir "resources\web\device_page_html\locales"
    $hmsDir = Join-Path $Dir "resources\hms"
    $trDir = Join-Path $Dir "resources\i18n\tr"
    New-Item -ItemType Directory -Force -Path $webDir, $devJsDir, $devLocDir, $hmsDir, $trDir | Out-Null

    [System.IO.File]::WriteAllText((Join-Path $webDir "text.js"), $TextJsBody, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $devJsDir "i18n.js"), $I18nBody, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $trDir "BambuStudio.mo"), $TrMoBody, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $devLocDir "tr_TR.js"), $TrDevBody, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $hmsDir "hms_en_01.json"), '{"en":{"0100":"Test"}}', [System.Text.UTF8Encoding]::new($false))
}

function Run-WithSandboxAppData {
    param([string]$AppDataRoot, [scriptblock]$Action)
    $oldAppData = $env:APPDATA
    $env:APPDATA = $AppDataRoot
    New-Item -ItemType Directory -Force -Path (Join-Path $AppDataRoot "BambuStudio") | Out-Null
    try {
        & $Action
    } finally {
        $env:APPDATA = $oldAppData
    }
}

$tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("bambu_ar_fixt_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tmpRoot | Out-Null

try {
    # --- TEST 1: Ownership-aware cleanup (unrelated version.dll, dbgeng.dll in SafeMode, custom hms_tr_custom.json) ---
    $dir1 = Join-Path $tmpRoot "case1_bambu"
    $app1 = Join-Path $tmpRoot "case1_appdata"
    New-MockBambuInstall -Dir $dir1 -TextJsBody "var LangText={en:{a:'1'}};" -I18nBody "window.BBL={i18n:{init:function(){return Promise.resolve();}}};"
    [System.IO.File]::WriteAllText((Join-Path $dir1 "version.dll"), "THIRD-PARTY-VERSION-DLL", [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $dir1 "dbgeng.dll"), "THIRD-PARTY-DBGENG-DLL", [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $dir1 "resources\hms\hms_tr_custom.json"), '{"tr":{"custom":1}}', [System.Text.UTF8Encoding]::new($false))

    Run-WithSandboxAppData -AppDataRoot $app1 -Action {
        $conf = Join-Path $app1 "BambuStudio\BambuStudio.conf"
        [System.IO.File]::WriteAllText($conf, '{"app":{"language":"fr_FR"}}', [System.Text.UTF8Encoding]::new($false))

        # Test ConfigOnly with SetLanguageConfig=0 does NOT alter language even in SafeModeNoDll=1
        & $installer -ConfigOnly -SetLanguageConfig 0 -SafeModeNoDll 1 | Out-Null
        $afterCfg = Get-Content -Raw -Encoding UTF8 $conf
        if ($afterCfg -notmatch '"language":"fr_FR"') { throw "FAIL [ConfigOnly]: changed language unexpectedly -> $afterCfg" }

        # Safe Mode install should preserve third-party version.dll, dbgeng.dll, and hms_tr_custom.json
        & $installer -BambuDir $dir1 -Silent -SafeModeNoDll 1 -SetLanguageConfig 1 | Out-Null
        if (-not (Test-Path (Join-Path $dir1 "version.dll"))) { throw "FAIL [case1]: third-party version.dll deleted during install" }
        if (-not (Test-Path (Join-Path $dir1 "dbgeng.dll"))) { throw "FAIL [case1]: third-party dbgeng.dll deleted in Safe Mode" }
        if (-not (Test-Path (Join-Path $dir1 "arabic_manifest.json"))) { throw "FAIL [case1]: manifest missing" }

        $afterSafeConf = Get-Content -Raw -Encoding UTF8 $conf
        if ($afterSafeConf -notmatch '"language"\s*:\s*"tr_TR"') { throw "FAIL [case1]: Safe Mode did not set tr_TR -> $afterSafeConf" }

        # Uninstall must restore fr_FR (NOT hardcoded en_GB!) and keep unrelated files
        & $installer -BambuDir $dir1 -Silent -Uninstall | Out-Null
        if (-not (Test-Path (Join-Path $dir1 "version.dll"))) { throw "FAIL [case1]: third-party version.dll deleted on uninstall" }
        if (-not (Test-Path (Join-Path $dir1 "dbgeng.dll"))) { throw "FAIL [case1]: third-party dbgeng.dll deleted on uninstall" }
        if (-not (Test-Path (Join-Path $dir1 "resources\hms\hms_tr_custom.json"))) { throw "FAIL [case1]: custom hms_tr_custom.json deleted on uninstall" }
        $afterUninstConf = Get-Content -Raw -Encoding UTF8 $conf
        if ($afterUninstConf -notmatch '"language"\s*:\s*"fr_FR"') { throw "FAIL [case1]: original fr_FR not restored -> $afterUninstConf" }
    }
    Write-Host "PASS [fixture] ownership_and_language_preservation" -ForegroundColor Green

    # --- TEST 2: Install -> Bambu Update -> Reinstall -> Uninstall preserves updated upstream files ---
    $dir2 = Join-Path $tmpRoot "case2_bambu"
    $app2 = Join-Path $tmpRoot "case2_appdata"
    New-MockBambuInstall -Dir $dir2 -TextJsBody "var UPSTREAM_V1=1;" -I18nBody "var I18N_V1=1;"

    Run-WithSandboxAppData -AppDataRoot $app2 -Action {
        $conf = Join-Path $app2 "BambuStudio\BambuStudio.conf"
        [System.IO.File]::WriteAllText($conf, '{"app":{"language":"en_GB"}}', [System.Text.UTF8Encoding]::new($false))

        & $installer -BambuDir $dir2 -Silent -SafeModeNoDll 0 -SetLanguageConfig 1 | Out-Null

        # Simulate Bambu Studio update overwriting text.js & i18n.js directly
        [System.IO.File]::WriteAllText((Join-Path $dir2 "resources\web\data\text.js"), "var UPSTREAM_V2=2;", [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $dir2 "resources\web\device_page_html\js\i18n.js"), "var I18N_V2=2;", [System.Text.UTF8Encoding]::new($false))

        # Reinstall Arabic -> must refresh .bak with UPSTREAM_V2 (not keep UPSTREAM_V1!)
        & $installer -BambuDir $dir2 -Silent -SafeModeNoDll 0 -SetLanguageConfig 1 | Out-Null

        # Uninstall -> must restore UPSTREAM_V2 (NOT UPSTREAM_V1!)
        & $installer -BambuDir $dir2 -Silent -Uninstall | Out-Null
        $restoredText = Get-Content -Raw -Encoding UTF8 (Join-Path $dir2 "resources\web\data\text.js")
        if ($restoredText -ne "var UPSTREAM_V2=2;") { throw "FAIL [case2]: stale V1 backup overwrote V2 -> '$restoredText'" }
    }
    Write-Host "PASS [fixture] refresh_backup_after_app_update" -ForegroundColor Green

    # --- TEST 3: Install -> Bambu Update -> Direct Uninstall (without reinstall) never clobbers V2 ---
    $dir3 = Join-Path $tmpRoot "case3_bambu"
    $app3 = Join-Path $tmpRoot "case3_appdata"
    New-MockBambuInstall -Dir $dir3 -TextJsBody "var V1_TEXT=1;" -I18nBody "var V1_I18N=1;"

    Run-WithSandboxAppData -AppDataRoot $app3 -Action {
        $conf = Join-Path $app3 "BambuStudio\BambuStudio.conf"
        [System.IO.File]::WriteAllText($conf, '{"app":{"language":"en_GB"}}', [System.Text.UTF8Encoding]::new($false))

        & $installer -BambuDir $dir3 -Silent -SafeModeNoDll 1 -SetLanguageConfig 1 | Out-Null
        # Simulate Bambu Studio update replacing text.js, i18n.js, tr\BambuStudio.mo
        [System.IO.File]::WriteAllText((Join-Path $dir3 "resources\web\data\text.js"), "var V2_NEW=1;", [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $dir3 "resources\i18n\tr\BambuStudio.mo"), "NEW_UPSTREAM_TR_MO", [System.Text.UTF8Encoding]::new($false))

        & $installer -BambuDir $dir3 -Silent -Uninstall | Out-Null
        $finalText = Get-Content -Raw -Encoding UTF8 (Join-Path $dir3 "resources\web\data\text.js")
        $finalTrMo = Get-Content -Raw -Encoding UTF8 (Join-Path $dir3 "resources\i18n\tr\BambuStudio.mo")
        if ($finalText -ne "var V2_NEW=1;") { throw "FAIL [case3]: direct uninstall overwrote V2 text.js -> '$finalText'" }
        if ($finalTrMo -ne "NEW_UPSTREAM_TR_MO") { throw "FAIL [case3]: direct uninstall overwrote V2 tr.mo -> '$finalTrMo'" }
        if (-not (Test-Path (Join-Path $dir3 "resources\web\data\text.js.bak"))) { throw "FAIL [case3]: uncertain backup was discarded" }
        if (-not (Test-Path (Join-Path $dir3 "arabic_manifest.json"))) { throw "FAIL [case3]: preserved backup lost its recovery record" }
    }
    Write-Host "PASS [fixture] direct_uninstall_preserves_updated_files" -ForegroundColor Green

    # --- TEST 4: Standalone Uninstall-Arabic.ps1 (copied alone without Install-Arabic.ps1) ---
    $dir4 = Join-Path $tmpRoot "case4_bambu"
    $app4 = Join-Path $tmpRoot "case4_appdata"
    $aloneDir = Join-Path $tmpRoot "case4_alone"
    New-Item -ItemType Directory -Force -Path $aloneDir | Out-Null
    Copy-Item $uninstaller (Join-Path $aloneDir "Uninstall-Arabic.ps1")
    New-MockBambuInstall -Dir $dir4 -TextJsBody "var STANDALONE=1;" -I18nBody "var SI=1;"

    Run-WithSandboxAppData -AppDataRoot $app4 -Action {
        $conf = Join-Path $app4 "BambuStudio\BambuStudio.conf"
        [System.IO.File]::WriteAllText($conf, '{"app":{"language":"de_DE"}}', [System.Text.UTF8Encoding]::new($false))
        & $installer -BambuDir $dir4 -Silent -SafeModeNoDll 0 -SetLanguageConfig 1 | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir4 "version.dll"), "KEEP-ME", [System.Text.UTF8Encoding]::new($false))

        & (Join-Path $aloneDir "Uninstall-Arabic.ps1") -BambuDir $dir4 -Silent | Out-Null
        if (-not (Test-Path (Join-Path $dir4 "version.dll"))) { throw "FAIL [case4]: standalone uninstaller deleted version.dll" }
        if (Test-Path (Join-Path $dir4 "dbgeng.dll")) { throw "FAIL [case4]: standalone uninstaller did not remove own dbgeng.dll" }
        $finalConf = Get-Content -Raw -Encoding UTF8 $conf
        if ($finalConf -notmatch '"language"\s*:\s*"de_DE"') { throw "FAIL [case4]: standalone uninstaller did not restore de_DE -> $finalConf" }
    }
    Write-Host "PASS [fixture] standalone_uninstaller_without_sibling" -ForegroundColor Green

    # --- TEST 5: Full -> Safe -> Full mode transitions ---
    $dir5 = Join-Path $tmpRoot "case5_bambu"
    $app5 = Join-Path $tmpRoot "case5_appdata"
    New-MockBambuInstall -Dir $dir5 -TextJsBody "var MODE_TEST=1;" -I18nBody "var MT=1;" -TrMoBody "ORIG-TR-MO" -TrDevBody "ORIG-TR-DEV"

    Run-WithSandboxAppData -AppDataRoot $app5 -Action {
        $conf = Join-Path $app5 "BambuStudio\BambuStudio.conf"
        [System.IO.File]::WriteAllText($conf, '{"app":{"language":"es_ES"}}', [System.Text.UTF8Encoding]::new($false))

        # Install Full Mode
        & $installer -BambuDir $dir5 -Silent -SafeModeNoDll 0 -SetLanguageConfig 1 | Out-Null
        if (-not (Test-Path (Join-Path $dir5 "dbgeng.dll"))) { throw "FAIL [case5]: dbgeng.dll missing after Full install" }
        if ((Get-Content -Raw -Encoding UTF8 $conf) -notmatch '"language"\s*:\s*"ar"') { throw "FAIL [case5]: language not set to ar" }

        # Switch to Safe Mode (must remove own dbgeng.dll, create hms_tr_01.json, backup/patch tr, set tr_TR)
        & $installer -BambuDir $dir5 -Silent -SafeModeNoDll 1 -SetLanguageConfig 1 | Out-Null
        if (Test-Path (Join-Path $dir5 "dbgeng.dll")) { throw "FAIL [case5]: own dbgeng.dll not removed switching Full -> Safe" }
        if (-not (Test-Path (Join-Path $dir5 "resources\hms\hms_tr_01.json"))) { throw "FAIL [case5]: hms_tr_01.json missing in Safe Mode" }
        if ((Get-Content -Raw -Encoding UTF8 $conf) -notmatch '"language"\s*:\s*"tr_TR"') { throw "FAIL [case5]: language not set to tr_TR" }

        # Switch back to Full Mode (must restore original Turkish files, remove own hms_tr_01.json, restore dbgeng.dll, set ar)
        & $installer -BambuDir $dir5 -Silent -SafeModeNoDll 0 -SetLanguageConfig 1 | Out-Null
        if (-not (Test-Path (Join-Path $dir5 "dbgeng.dll"))) { throw "FAIL [case5]: dbgeng.dll missing switching Safe -> Full" }
        if (Test-Path (Join-Path $dir5 "resources\hms\hms_tr_01.json")) { throw "FAIL [case5]: own hms_tr_01.json left behind after Safe -> Full" }
        if ((Get-Content -Raw -Encoding UTF8 (Join-Path $dir5 "resources\i18n\tr\BambuStudio.mo")) -ne "ORIG-TR-MO") { throw "FAIL [case5]: Turkish .mo not restored on Safe -> Full" }
        if ((Get-Content -Raw -Encoding UTF8 $conf) -notmatch '"language"\s*:\s*"ar"') { throw "FAIL [case5]: language not set back to ar" }

        # Uninstall restores original es_ES
        & $installer -BambuDir $dir5 -Silent -Uninstall | Out-Null
        if ((Get-Content -Raw -Encoding UTF8 $conf) -notmatch '"language"\s*:\s*"es_ES"') { throw "FAIL [case5]: original es_ES not restored after uninstall" }
    }
    Write-Host "PASS [fixture] mode_transition_full_to_safe_and_back" -ForegroundColor Green

    # --- TEST 6: Scoped keyword customization (boldness & object) never clobbers Width/Cut ---
    $dir6 = Join-Path $tmpRoot "case6_bambu"
    $app6 = Join-Path $tmpRoot "case6_appdata"
    New-MockBambuInstall -Dir $dir6 -TextJsBody "var KW_TEST=1;" -I18nBody "var KW=1;"

    Run-WithSandboxAppData -AppDataRoot $app6 -Action {
        $kwPath = Join-Path $app6 "BambuStudio\arabic_keywords.json"
        $kwJson = '{"boldness":{"option":"thikhanah","custom":""},"object":{"option":"kain","custom":""}}'
        [System.IO.File]::WriteAllText($kwPath, $kwJson, [System.Text.UTF8Encoding]::new($false))

        & $installer -BambuDir $dir6 -Silent -SafeModeNoDll 0 -SetLanguageConfig 0 | Out-Null
        $genMo = Join-Path $dir6 "resources\i18n\ar\BambuStudio.mo"
        if (-not (Test-Path $genMo)) { throw "FAIL [case6]: customized ar\\BambuStudio.mo not generated" }

        $pyOut = python -c "
import gettext
from pathlib import Path
gt = gettext.GNUTranslations(Path(r'$genMo').open('rb'))
assert gt.gettext('Boldness') == 'الثخانة', gt.gettext('Boldness')
assert gt.gettext('Width') == 'العرض', gt.gettext('Width')
assert gt.gettext('Objects') == 'الكائنات', gt.gettext('Objects')
assert gt.gettext('Object') == 'الكائن', gt.gettext('Object')
assert 'القطع' in gt.gettext('Retraction distance when cut'), gt.gettext('Retraction distance when cut')
print('SCOPED_MO_OK')
"
        if ($LASTEXITCODE -ne 0 -or ($pyOut -join "`n") -notmatch "SCOPED_MO_OK") {
            throw "FAIL [case6]: scoped keyword replacement verification failed -> $pyOut"
        }
    }
    Write-Host "PASS [fixture] scoped_keyword_customization_preserves_collisions" -ForegroundColor Green

    # --- TEST 7: -UpdateIfChanged detects BambuStudio.dll updates and re-applies saved preferences ---
    $dir7 = Join-Path $tmpRoot "case7_bambu"
    $app7 = Join-Path $tmpRoot "case7_appdata"
    New-MockBambuInstall -Dir $dir7 -TextJsBody "var SYNC_V1=1;" -I18nBody "var SV1=1;"
    [System.IO.File]::WriteAllText((Join-Path $dir7 "BambuStudio.dll"), "MOCK_BAMBU_DLL_V1", [System.Text.UTF8Encoding]::new($false))

    Run-WithSandboxAppData -AppDataRoot $app7 -Action {
        $kwPath = Join-Path $app7 "BambuStudio\arabic_keywords.json"
        [System.IO.File]::WriteAllText($kwPath, '{"boldness":{"option":"thikhanah","custom":""}}', [System.Text.UTF8Encoding]::new($false))

        & $installer -BambuDir $dir7 -Silent -FontPreset Tahoma -FontScale 1.30 -SafeModeNoDll 0 -SetLanguageConfig 0 | Out-Null
        $manifestBefore = Get-Content -Raw -Encoding UTF8 (Join-Path $dir7 "arabic_manifest.json") | ConvertFrom-Json
        if (-not $manifestBefore.bambu_dll_sha256) { throw "FAIL [case7]: bambu_dll_sha256 not recorded" }

        $iniBefore = Get-Content -Raw -Encoding UTF8 (Join-Path $dir7 "bambu_arabic.ini")
        if ($iniBefore -notmatch "font_regular=tahoma\.ttf" -or $iniBefore -notmatch "font_scale=1\.30") {
            throw "FAIL [case7]: initial saved preferences missing -> $iniBefore"
        }

        # Overwrite BambuStudio.dll + text.js to simulate an app update (different DLL SHA-256)
        [System.IO.File]::WriteAllText((Join-Path $dir7 "BambuStudio.dll"), "MOCK_BAMBU_DLL_V2_UPDATED", [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $dir7 "resources\web\data\text.js"), "var SYNC_V2_UPDATED=1;", [System.Text.UTF8Encoding]::new($false))

        # Run -UpdateIfChanged; should detect DLL change and re-apply Tahoma/1.30 + custom keywords + re-patch V2 text.js
        & $installer -BambuDir $dir7 -UpdateIfChanged -SetLanguageConfig 0 | Out-Null
        $manifestAfter = Get-Content -Raw -Encoding UTF8 (Join-Path $dir7 "arabic_manifest.json") | ConvertFrom-Json
        if ($manifestAfter.bambu_dll_sha256 -eq $manifestBefore.bambu_dll_sha256) {
            throw "FAIL [case7]: -UpdateIfChanged did not refresh bambu_dll_sha256"
        }
        $updatedTextJs = Get-Content -Raw -Encoding UTF8 (Join-Path $dir7 "resources\web\data\text.js")
        if ($updatedTextJs -notmatch "SYNC_V2_UPDATED" -or $updatedTextJs -notmatch "BEGIN_BAMBU_ARABIC") {
            throw "FAIL [case7]: updated text.js was not cleanly preserved and re-localized"
        }
        # Re-running -UpdateIfChanged with no DLL change is a clean no-op
        $noopOut = (& $installer -BambuDir $dir7 -UpdateIfChanged *>&1 | ForEach-Object { "$_" }) -join "`n"
        if ($noopOut -notmatch "up to date") {
            throw "FAIL [case7]: second -UpdateIfChanged did not report up-to-date -> $noopOut"
        }
    }
    Write-Host "PASS [fixture] update_if_changed_syncs_after_app_update" -ForegroundColor Green

    Write-Host "All installer & recovery fixture tests passed!" -ForegroundColor Green
} finally {
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $tmpRoot
}
