$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$Root = $repoRoot
. (Join-Path $repoRoot 'Recovery-Core.ps1')
$tokens = $null; $parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'Install-Arabic.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'Installer parsing failed.' }
foreach ($fn in $ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] }) {
    Invoke-Expression $fn.Extent.Text
}
. (Join-Path $repoRoot 'Diagnostics.ps1')
$base = Join-Path ([IO.Path]::GetTempPath()) ('bambu_ar_recovery_' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($base) | Out-Null
$oldAppData = $env:APPDATA
$env:APPDATA = Join-Path $base 'profile'
[IO.Directory]::CreateDirectory((Join-Path $env:APPDATA 'BambuStudio')) | Out-Null
$script:checked = 0
function Assert-True([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Pass([string]$Name) { $script:checked++; Write-Host "PASS [recovery] $Name" }
function New-Fixture([string]$Name) {
    $d = Join-Path $base $Name
    foreach ($sub in @('resources\i18n\tr', 'resources\web\data', 'resources\web\device_page_html\js', 'resources\web\device_page_html\locales')) {
        [IO.Directory]::CreateDirectory((Join-Path $d $sub)) | Out-Null
    }
    [IO.File]::WriteAllText((Join-Path $d 'bambu-studio.exe'), 'MOCK')
    [IO.File]::WriteAllText((Join-Path $d 'resources\i18n\tr\BambuStudio.mo'), 'ORIGINAL_TR')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js'), 'var ORIGINAL=1;')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\device_page_html\js\i18n.js'), 'var ORIGINAL_I18N=1;')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\device_page_html\locales\tr_TR.js'), 'ORIGINAL_TR_LOCALE')
    return $d
}
function Install-Fixture([string]$Target, [bool]$Safe = $true) {
    Invoke-InstallCore -TargetDir $Target -Preset SegoeUI -CustReg '' -CustBold '' -Scale 1.1 -UseArConf $false -UseWebRtl $true -UseBidi $true -UseHms $false -UseLog $false -UseEnabled $true -UseSafeNoDll $Safe
}
try {
    $d = New-Fixture 'late-failure'
    $savedFunction = (Get-Item Function:Write-AddonIni).ScriptBlock
    $profileIni = Join-Path $env:APPDATA 'BambuStudio\arabic_addon.ini'
    [IO.File]::WriteAllText($profileIni, 'ORIGINAL_PROFILE')
    Set-Item Function:Write-AddonIni {
        param([bool]$Enabled,[bool]$Logging,[bool]$Bidi,[double]$Scale,[string]$FontReg,[string]$FontBold,[bool]$RtlWeb,[bool]$SafeNoDll)
        & $savedFunction @PSBoundParameters
        throw 'Injected profile write failure'
    }
    $failed = $false
    try { Install-Fixture $d } catch { $failed = $true } finally { Set-Item Function:Write-AddonIni $savedFunction }
    Assert-True $failed 'Fault injection did not run'
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\i18n\tr\BambuStudio.mo')) -eq 'ORIGINAL_TR') 'Failure lost original Turkish catalog'
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\web\data\text.js')) -eq 'var ORIGINAL=1;') 'Failure left patched web resources'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d '.arabic-transaction.json'))) 'Successful rollback left a journal'
    Assert-True (-not (Test-Path -LiteralPath (Get-ManifestPath $d))) 'Failed first install left an active manifest'
    Assert-True ([IO.File]::ReadAllText($profileIni) -eq 'ORIGINAL_PROFILE') 'Profile preferences were not rolled back'
    Pass 'late_failure_rolls_back_all_resources'

    $d = New-Fixture 'restart'
    Start-AddonTransaction $d
    Write-ManagedText (Join-Path $d 'resources\i18n\tr\BambuStudio.mo') 'INTERRUPTED_WRITE'
    # Simulate process death without executing rollback; restart reads persisted intent.
    $script:ArabicTransaction = $null
    $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null
    Start-AddonTransaction $d
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\i18n\tr\BambuStudio.mo')) -eq 'ORIGINAL_TR') 'Restart did not recover prior operation'
    Undo-AddonTransaction
    Pass 'restart_recovers_persisted_journal'

    $d = New-Fixture 'committed-cleanup'
    Start-AddonTransaction $d
    $acl = Get-Acl -LiteralPath $script:ArabicTransaction.stage
    Assert-True $acl.AreAccessRulesProtected 'Private recovery snapshots inherited broad folder ACLs'
    $lockDenied = $false
    try { $otherLock = [IO.File]::Open((Join-Path $d '.arabic-operation.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $otherLock.Dispose() } catch { $lockDenied = $true }
    Assert-True $lockDenied 'Concurrent operation lock was not exclusive'
    $web = Join-Path $d 'resources\web\data\text.js'
    Write-ManagedText $web 'COMMITTED'
    $script:ArabicTransaction.phase = 'committed'; Save-RecoveryJournal
    $script:ArabicTransaction = $null; $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null
    Start-AddonTransaction $d
    Assert-True ([IO.File]::ReadAllText($web) -eq 'COMMITTED') 'Restart rolled back an already committed operation'
    Undo-AddonTransaction
    Pass 'committed_cleanup_exclusive_lock_and_private_snapshots'

    $d = New-Fixture 'invalid-journal'
    Start-AddonTransaction $d
    Write-ManagedText (Join-Path $d 'resources\web\data\text.js') 'PATCH'
    $journal = Join-Path $d '.arabic-transaction.json'
    $record = Get-Content -LiteralPath $journal -Raw | ConvertFrom-Json
    $record | Add-Member -NotePropertyName phase -NotePropertyValue 'committed'
    $record.files[0].snapshot = '..\untouched.txt'
    $untouched = Join-Path $d 'untouched.txt'; [IO.File]::WriteAllText($untouched, 'PRESERVE')
    [IO.File]::WriteAllText($journal, ($record | ConvertTo-Json -Depth 8))
    $script:ArabicTransaction = $null; $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null
    $failed = $false; try { Start-AddonTransaction $d } catch { $failed = $true }
    Assert-True $failed 'Committed journal bypassed path validation'
    Assert-True ([IO.File]::ReadAllText($untouched) -eq 'PRESERVE') 'Invalid snapshot path removed an unrelated file'
    Assert-True (Test-Path -LiteralPath $journal) 'Invalid journal discarded'
    Pass 'committed_journal_cannot_bypass_path_validation'

    $d = New-Fixture 'backup-corruption'; Install-Fixture $d
    $backup = Join-Path $d 'resources\web\data\text.js.bak'
    [IO.File]::WriteAllText($backup, 'CORRUPT')
    Invoke-UninstallCore $d
    Assert-True ([IO.File]::ReadAllText($backup) -eq 'CORRUPT') 'Damaged backup was discarded'
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\web\data\text.js')) -ne 'CORRUPT') 'Damaged backup was restored'
    Assert-True (Test-Path -LiteralPath (Get-ManifestPath $d)) 'Damaged backup lost its manifest record'
    Pass 'damaged_backup_preserved_without_restoring'

    $d = New-Fixture 'missing-target'; Install-Fixture $d
    $web = Join-Path $d 'resources\web\data\text.js'
    Remove-Item -LiteralPath $web
    Invoke-UninstallCore $d
    Assert-True ([IO.File]::ReadAllText($web) -eq 'var ORIGINAL=1;') 'Missing target was not restored'
    Pass 'valid_backup_recovers_missing_target'

    $d = New-Fixture 'replaced-dll'; Install-Fixture $d $false
    [IO.File]::WriteAllText((Join-Path $d 'dbgeng.dll'), 'OTHER_ADDON')
    Invoke-UninstallCore $d
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'dbgeng.dll')) -eq 'OTHER_ADDON') 'Replacement DLL was deleted'
    Assert-True (Test-Path -LiteralPath (Get-ManifestPath $d)) 'Changed DLL lost its manifest record'
    Pass 'replacement_dll_preserved'

    $d = New-Fixture 'preexisting-arabic'
    [IO.Directory]::CreateDirectory((Join-Path $d 'resources\i18n\ar')) | Out-Null
    $catalog = Join-Path $d 'resources\i18n\ar\BambuStudio.mo'
    $other = Join-Path $d 'resources\i18n\ar\custom.txt'
    [IO.File]::WriteAllText($catalog, 'PREEXISTING_ARABIC')
    [IO.File]::WriteAllText($other, 'UNRELATED')
    Install-Fixture $d; Invoke-UninstallCore $d
    Assert-True ([IO.File]::ReadAllText($catalog) -eq 'PREEXISTING_ARABIC') 'Pre-existing Arabic catalog lost'
    Assert-True ([IO.File]::ReadAllText($other) -eq 'UNRELATED') 'Untracked sibling file deleted'
    Pass 'preexisting_and_untracked_arabic_resources_preserved'

    $d = New-Fixture 'invalid-manifest'; Install-Fixture $d
    [IO.File]::WriteAllText((Get-ManifestPath $d), '{bad json')
    $sha = Get-FileSha256 (Join-Path $d 'resources\web\data\text.js')
    $failed = $false; try { Invoke-UninstallCore $d } catch { $failed = $true }
    Assert-True $failed 'Invalid manifest was ignored'
    Assert-True ((Get-FileSha256 (Join-Path $d 'resources\web\data\text.js')) -eq $sha) 'Invalid manifest triggered mutations'
    Pass 'invalid_manifest_stops_without_cleanup'

    $d = New-Fixture 'rollback-conflict'
    Start-AddonTransaction $d
    $web = Join-Path $d 'resources\web\data\text.js'
    Write-ManagedText $web 'OUR_PATCH'
    [IO.File]::WriteAllText($web, 'EXTERNAL_EDIT')
    $failed = $false; try { Undo-AddonTransaction } catch { $failed = $true }
    Assert-True $failed 'Unexpected external edit was overwritten'
    Assert-True ([IO.File]::ReadAllText($web) -eq 'EXTERNAL_EDIT') 'External edit was lost'
    Assert-True (Test-Path -LiteralPath (Join-Path $d '.arabic-transaction.json')) 'Unresolved journal discarded'
    Pass 'conflicting_rollback_preserves_external_edit_and_journal'

    $d = New-Fixture 'locked-dll'; Install-Fixture $d $false
    $locked = [IO.File]::Open((Join-Path $d 'dbgeng.dll'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    $failed = $false
    try { Invoke-UninstallCore $d } catch { $failed = $true } finally { $locked.Dispose() }
    Assert-True $failed 'Locked-file deletion should fail'
    Assert-True (Test-Path -LiteralPath (Get-ManifestPath $d)) 'Failed uninstall discarded manifest'
    Invoke-UninstallCore $d
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'dbgeng.dll'))) 'Retry could not remove original hook'
    Pass 'failed_uninstall_preserves_state_for_retry'

    $d = New-Fixture 'diagnostics'
    $status = Join-Path $env:APPDATA 'BambuStudio\arabic_runtime_status.ini'
    [IO.File]::WriteAllText($status, "schema_version=1`nprocess_id=$PID`nhooks_enabled=1`ntext_tool=1`n")
    $report = Get-AddonDiagnostics $d
    Assert-True ($report -match 'Runtime capabilities: unverified') 'Stale or other-process report treated as active'
    Assert-True (-not $report.Contains($base)) 'Diagnostic report exposed absolute profile path'
    Pass 'diagnostics_reject_stale_reports_and_omit_private_paths'

    $choices = @{ boldness = @{ option = 'thikhanah'; custom = '' }; object = @{ option = 'kain'; custom = '' } }
    $preview = (Get-PreviewCatalogSamples $choices) -join "`n"
    Assert-True ($preview.Contains('الثخانة') -and $preview.Contains('الكائنات')) 'Preview did not reflect scoped keyword choices'
    Pass 'preview_reflects_customized_catalog'
    . (Join-Path $repoRoot 'Compatibility.ps1')
    Assert-True ((Convert-BambuVersion '2.9.2.63 (build)') -eq '02.09.02.63') 'Version normalization failed'
    Assert-True ((Convert-BambuVersion 'garbage') -eq '') 'Invalid version accepted'
    $d = New-Fixture 'version-resource'
    Remove-Item -LiteralPath (Join-Path $d 'bambu-studio.exe')
    Add-Type -TypeDefinition @'
using System.Reflection;
[assembly: AssemblyFileVersion("2.9.2.63")]
[assembly: AssemblyInformationalVersion("2.9.2")]
public class VersionFixture { public static void Main() {} }
'@ -OutputAssembly (Join-Path $d 'bambu-studio.exe') -OutputType ConsoleApplication
    $version = Get-BambuVersionSummary $d
    Assert-True ($version.installed -eq '02.09.02.63' -and $version.state -eq 'tested') 'Selected executable version not detected'
    Assert-True ($version.latest_tested -eq (Get-CompatibilityInfo).latest_tested_version) 'Latest tested version drifted'
    $oldVersionFn = (Get-Item Function:Get-BambuAppVersion).ScriptBlock
    try {
        Set-Item Function:Get-BambuAppVersion { return '02.10.00.01' }
        Assert-True ((Get-BambuVersionSummary $d).state -eq 'newer-untested') 'Newer build marked tested'
        Set-Item Function:Get-BambuAppVersion { return '02.08.00.01' }
        Assert-True ((Get-BambuVersionSummary $d).state -eq 'untested') 'Older unlisted build marked tested'
        Set-Item Function:Get-BambuAppVersion { return 'unknown' }
        Assert-True ((Get-BambuVersionSummary $d).state -eq 'unknown') 'Unknown build marked tested'
    } finally { Set-Item Function:Get-BambuAppVersion $oldVersionFn }
    Pass 'installed_version_resource_latest_tested_and_unknown_builds'

    $iniPath = Join-Path $env:APPDATA 'BambuStudio\arabic_addon.ini'
    [IO.File]::WriteAllText($iniPath, "native_fonts=0`nnative_min_points=13.5`n")
    Write-AddonIni -Enabled $true -Logging $false -Bidi $true -Scale 1.2 -FontReg 'tahoma.ttf' -FontBold 'tahomabd.ttf' -RtlWeb $true -SafeNoDll $false
    $nativePrefs = Read-AddonIni
    Assert-True (-not $nativePrefs.native_fonts -and $nativePrefs.native_min_points -eq 13.5 -and $nativePrefs.font_scale -eq 1.2) 'Saving preferences discarded native font opt-out/minimum'
    [IO.File]::WriteAllText($iniPath, "native_min_points=6`n")
    Assert-True ((Read-AddonIni).native_min_points -eq 12) 'Invalid minimum point size accepted'
    Pass 'native_font_opt_out_and_minimum_survive_preference_save'

    # Legacy pre-manifest / CopyToFolder uninstall detection & cleanup
    $d = New-Fixture 'legacy-untracked'
    $dllBuilt = Join-Path $repoRoot 'runtime_hook\build\dbgeng.dll'
    if (Test-Path -LiteralPath $dllBuilt) { Copy-Item -LiteralPath $dllBuilt -Destination (Join-Path $d 'dbgeng.dll') -Force }
    [IO.Directory]::CreateDirectory((Join-Path $d 'resources\i18n\ar')) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'translations\BambuStudio.mo') -Destination (Join-Path $d 'resources\i18n\ar\BambuStudio.mo') -Force
    [IO.Directory]::CreateDirectory((Join-Path $d 'resources\fonts')) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'assets\fonts\NotoSansArabic-Regular.ttf') -Destination (Join-Path $d 'resources\fonts\NotoSansArabic-Regular.ttf') -Force
    [IO.File]::WriteAllText((Join-Path $d 'bambu_arabic.ini'), "font_scale=1.10`nbidi_shaping=1`n")
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\device_page_html\locales\ar.js'), "// Generated by BambuStudio-Arabic.`n")
    [IO.Directory]::CreateDirectory((Join-Path $d 'resources\hms')) | Out-Null
    [IO.File]::WriteAllText((Join-Path $d 'resources\hms\hms_ar_01.json'), '{"ar":{"0":"err"}}')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js.bak'), 'var ORIGINAL=1;')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js'), "var ORIGINAL=1;`n// BEGIN_BAMBU_ARABIC`nvar AR=1;`n// END_BAMBU_ARABIC`n")
    [IO.File]::WriteAllText((Join-Path $d 'resources\i18n\ar\user_note.txt'), 'KEEP_ME')
    $detectedLegacy = @(Get-DetectedLegacyLocalizationFiles $d)
    Assert-True ($detectedLegacy.Count -ge 6) 'Legacy localization files were not detected'
    Invoke-UninstallCore $d
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'dbgeng.dll'))) 'Legacy hook DLL not removed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'bambu_arabic.ini'))) 'Legacy ini not removed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'resources\i18n\ar\BambuStudio.mo'))) 'Legacy Arabic MO not removed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'resources\fonts\NotoSansArabic-Regular.ttf'))) 'Legacy Noto font not removed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'resources\web\device_page_html\locales\ar.js'))) 'Legacy web locale not removed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'resources\hms\hms_ar_01.json'))) 'Legacy HMS file not removed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'resources\web\data\text.js.bak'))) 'Legacy text.js.bak not cleaned'
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\web\data\text.js')) -eq 'var ORIGINAL=1;') 'Legacy text.js was not restored cleanly'
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\i18n\ar\user_note.txt')) -eq 'KEEP_ME') 'Unrelated sibling file in ar folder was removed'
    Pass 'legacy_outdated_localization_cleanup_on_uninstall'

    # Force install overrides verification/backup failures after user confirmation
    $d = New-Fixture 'force-install'
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js.bak'), 'var ORIGINAL=1;')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js'), "var ORIGINAL=1;`n// BEGIN_BAMBU_ARABIC`nvar OLD_AR=1;`n// END_BAMBU_ARABIC`n")
    [IO.File]::WriteAllText((Get-ManifestPath $d), '{corrupt_manifest')
    $errMsg = ''; try { Install-Fixture $d $true } catch { $errMsg = $_.Exception.Message }
    Assert-True ($errMsg -and (Test-IsBackupOrVerificationFailure $errMsg)) "Corrupt manifest error not recognized as forceable: $errMsg"
    Invoke-InstallCore -TargetDir $d -Preset SegoeUI -CustReg '' -CustBold '' -Scale 1.1 -UseArConf $false -UseWebRtl $true -UseBidi $true -UseHms $false -UseLog $false -UseEnabled $true -UseSafeNoDll $true -UseForce $true
    Assert-True ((Read-InstallManifest $d).mode -eq 'safe_nodll') 'Force install did not repair manifest'
    Assert-True ([IO.File]::ReadAllText((Join-Path $d 'resources\web\data\text.js.bak')) -eq 'var ORIGINAL=1;') 'Force install did not preserve clean text.js backup'
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js.bak'), 'CORRUPT')
    $errMsg = ''; try { Install-Fixture $d $true } catch { $errMsg = $_.Exception.Message }
    Assert-True ($errMsg -and (Test-IsBackupOrVerificationFailure $errMsg)) "Damaged backup error not recognized as forceable: $errMsg"
    Invoke-InstallCore -TargetDir $d -Preset SegoeUI -CustReg '' -CustBold '' -Scale 1.1 -UseArConf $false -UseWebRtl $true -UseBidi $true -UseHms $false -UseLog $false -UseEnabled $true -UseSafeNoDll $true -UseForce $true
    $cleanBak = [IO.File]::ReadAllText((Join-Path $d 'resources\web\data\text.js.bak'))
    Assert-True ($cleanBak.Trim() -eq 'var ORIGINAL=1;' -and $cleanBak -notmatch 'BEGIN_BAMBU_ARABIC') 'Force install left markers in refreshed backup'
    Pass 'force_install_recovers_from_untracked_backup_and_corrupt_manifest'

    # Force uninstall cleans corrupt manifest & damaged backups
    [IO.File]::WriteAllText((Get-ManifestPath $d), '{corrupt_manifest')
    [IO.File]::WriteAllText((Join-Path $d 'resources\web\data\text.js.bak'), 'CORRUPT')
    Invoke-UninstallCore $d -Force
    Assert-True (-not (Test-Path -LiteralPath (Get-ManifestPath $d))) 'Force uninstall left corrupt manifest'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d 'resources\web\data\text.js.bak'))) 'Force uninstall left corrupt backup'
    Assert-True (([IO.File]::ReadAllText((Join-Path $d 'resources\web\data\text.js'))).Trim() -eq 'var ORIGINAL=1;') 'Force uninstall did not strip markers from text.js'
    Pass 'force_uninstall_cleans_corrupt_manifest_and_damaged_backups'

    Write-Host "All $script:checked recovery/diagnostics/preview checks passed."
} finally {
    $env:APPDATA = $oldAppData
    if ($script:RecoveryLock) { $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null }
    $script:ArabicTransaction = $null
    $resolved = [IO.Path]::GetFullPath($base)
    if ($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\') -and
        (Split-Path -Leaf $resolved) -match '^bambu_ar_recovery_[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
