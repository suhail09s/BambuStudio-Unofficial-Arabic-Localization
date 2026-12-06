param([Parameter(Mandatory=$true)][string]$OutputDir)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
[IO.Directory]::CreateDirectory($OutputDir) | Out-Null
$env:APPDATA = Join-Path $OutputDir 'sandbox-profile'
[IO.Directory]::CreateDirectory((Join-Path $env:APPDATA 'BambuStudio')) | Out-Null
$installer = Join-Path $root 'Install-Arabic.ps1'
$source = [IO.File]::ReadAllText($installer, [Text.Encoding]::UTF8)
# Tests must surface failures to CI, never open the production startup error dialog.
$parseTokens = $null; $parseErrors = $null
$sourceAst = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$parseTokens, [ref]$parseErrors)
foreach ($trapAst in $sourceAst.EndBlock.Traps) { $source = $source.Replace($trapAst.Extent.Text, '') }
# Exercise the actual source/UI without changing the installer entry point or
# clicking any install/uninstall action. Only the final modal call is substituted.
$source = $source.Replace('$Root = $PSScriptRoot', ('$Root = ''' + $root.Replace("'", "''") + "'"))
$handlerSetup = @'
$script:UiThreadFailure = $null
$uiExceptionHandler = [Threading.ThreadExceptionEventHandler] {
    param($sender, $eventArgs)
    $script:UiThreadFailure = $eventArgs.Exception
    [IO.File]::WriteAllText((Join-Path $OutputDir 'ui-exception.txt'), $eventArgs.Exception.ToString())
    if ($form) { $form.Close() }
}
[Windows.Forms.Application]::add_ThreadException($uiExceptionHandler)
'@
$source = $source.Replace('[System.Windows.Forms.Application]::EnableVisualStyles()', ($handlerSetup + "`n[System.Windows.Forms.Application]::EnableVisualStyles()"))
$source = $source.Replace('[void]$form.ShowDialog()', @'
try {
    $form.StartPosition = 'Manual'
    $form.Location = [Drawing.Point]::new(-30000,-30000)
    $form.ShowInTaskbar = $false
    $form.Opacity = 0
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    foreach ($tab in @($tabGeneral, $tabKeywords, $tabTextHelper)) {
        $tabs.SelectedTab = $tab
        if ($tab -eq $tabPreview) { Update-InstallerPreview; Update-InstallerDiagnostics }
        if ($tab -eq $tabTextHelper) { Update-ArabicTextHelper }
        [Windows.Forms.Application]::DoEvents()
        $bitmap = New-Object Drawing.Bitmap($form.Width, $form.Height)
        try {
            $form.DrawToBitmap($bitmap, [Drawing.Rectangle]::new(0,0,$form.Width,$form.Height))
            $filename = if ($tab -eq $tabGeneral) { 'installer-general.png' } elseif ($tab -eq $tabKeywords) { 'installer-keywords.png' } elseif ($tab -eq $tabTextHelper) { 'installer-text-helper.png' } else { 'installer-preview.png' }
            $bitmap.Save((Join-Path $OutputDir $filename), [Drawing.Imaging.ImageFormat]::Png)
        } finally { $bitmap.Dispose() }
    }
    Update-InstallerPreview
    if ($previewBox.Text -match 'Preview unavailable' -or -not $previewBox.Text.Contains('Seam:')) { throw 'Font/terms preview did not render.' }
    if ($lblInlineFontPreview.Text -match 'unavailable' -or -not $lblInlineFontPreview.Text.Contains('PLA 1')) { throw 'Inline font preview did not render.' }
    if ($cmbFont.DrawMode -ne [Windows.Forms.DrawMode]::OwnerDrawVariable -or $cmbFont.Items.Count -lt 5) { throw 'Visual font discovery dropdown missing Noto Sans Arabic / Custom options.' }

    if ($cmbFont.Items[1].Preset -ne 'NotoSansArabic' -or $cmbFont.Items[1].NativeOk) { throw 'Noto Sans Arabic preset/warning metadata mismatch.' }
    if (-not $cmbFont.Items[$cmbFont.Items.Count - 1].IsBrowse) { throw 'Custom TTF browse option missing.' }
    if (-not $lblVersions.Text.Contains((Get-CompatibilityInfo).latest_tested_version)) { throw 'Latest tested version missing from UI.' }
    Update-InstallerDiagnostics
    if (-not $diagBox.Text.Contains('Latest recorded tested version:')) { throw 'Version diagnostics missing.' }
    if ($tabs.TabPages.Count -ne 3 -or $tabs.TabPages.Contains($tabPreview) -or -not $tabs.TabPages.Contains($tabTextHelper)) { throw 'Expected 3 tabs (Install, Keywords, Text Helper) with Preview hidden' }
    if (-not $btnSaveLog.Visible) { throw 'Save log button is missing' }
    $shapedSample = ConvertTo-ShapedArabicText -Text 'برنامج بامبو لاب' -JoinLetters $true -ReverseVisual $true -StripMarks $false
    if (-not $shapedSample -or -not ($shapedSample -match '[ﹰ-ﻼ]')) { throw "Text Helper shaping failed: $shapedSample" }
    $shapedMixed = ConvertTo-ShapedArabicText -Text 'PLA 1: طباعة' -JoinLetters $true -ReverseVisual $true -StripMarks $false
    if (-not $shapedMixed.Contains('PLA 1')) { throw "Text Helper BiDi broke mixed label: $shapedMixed" }
    $uiLang = 'en'; Apply-UiStrings
    Update-InstallerPreview
    $cmbFont.SelectedIndex = 1; Update-InstallerPreview
    if ($previewBox.Text -match 'Preview unavailable') { throw 'Bundled font preview unavailable.' }
    if ($script:UiThreadFailure) { throw $script:UiThreadFailure }
    for ($index=0; $index -lt 4; $index++) {
        $cmbFont.SelectedIndex = $index
        for ($size=0; $size -lt $scaleValues.Count; $size++) {
            $cmbScale.SelectedIndex = $size
            Update-InstallerPreview
            [Windows.Forms.Application]::DoEvents()
            if ($script:UiThreadFailure) { throw $script:UiThreadFailure }
            if ($previewBox.Text -match 'Preview unavailable') { throw $previewBox.Text }
        }
    }
    $uiLang = 'en'; Apply-UiStrings
    $tabs.SelectedTab = $tabGeneral
    Start-InstallerOperation
    Report-InstallProgress 55 'Updating Home and Device translations...' 'جارٍ تحديث ترجمة الصفحة الرئيسية والأجهزة...'
    if ($btnInstall.Enabled -or $tabs.Enabled -or $btnLangToggle.Enabled) { throw 'Operation controls were not locked' }
    if ($script:installProgress.Value -ne 55 -or -not $script:installStatus.Text.Contains('Home')) { throw 'Progress/status was not displayed' }
    $form.Close(); [Windows.Forms.Application]::DoEvents()
    if ($form.IsDisposed) { throw 'Installer closed while an operation was active' }
    $bitmap = New-Object Drawing.Bitmap($form.Width, $form.Height)
    try {
        $form.DrawToBitmap($bitmap, [Drawing.Rectangle]::new(0,0,$form.Width,$form.Height))
        $bitmap.Save((Join-Path $OutputDir 'installer-progress.png'), [Drawing.Imaging.ImageFormat]::Png)
    } finally { $bitmap.Dispose() }
    Report-InstallProgress 100 'Installation completed.' 'اكتمل التثبيت.'
    Finish-InstallerOperation
    if (-not $btnInstall.Enabled -or -not $tabs.Enabled -or -not $script:installStatus.Text.Contains('completed')) { throw 'Completion status/controls were not retained' }
    $chkSafeNoDll.Checked = $true; Sync-SafeModeControlStates
    if ($cmbFont.Enabled -or $cmbScale.Enabled) { throw 'Safe Mode exposed inactive font controls' }
    $log = Join-Path $env:APPDATA 'BambuStudio\arabic_hook.log'
    $savedLog = Join-Path $OutputDir 'exported-arabic-hook.log'
    $logBytes = [Text.Encoding]::UTF8.GetBytes("sample log / سجل اختبار`n")
    [IO.File]::WriteAllBytes($log, $logBytes)
    $writer = [IO.File]::Open($log, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite)
    try { Export-HookLog $savedLog } finally { $writer.Dispose() }
    if ((Get-FileHash $log).Hash -ne (Get-FileHash $savedLog).Hash) { throw 'Log export changed bytes or original log' }
    [IO.File]::WriteAllText($savedLog, 'old export'); Export-HookLog $savedLog
    if ((Get-FileHash $log).Hash -ne (Get-FileHash $savedLog).Hash) { throw 'Export did not replace an existing destination' }
    $rejected = $false; try { Export-HookLog $log } catch { $rejected = $true }
    if (-not $rejected) { throw 'Export allowed overwriting the source log' }
    Remove-Item -LiteralPath $log
    $rejected = $false; try { Export-HookLog $savedLog } catch { $rejected = $true }
    if (-not $rejected -or -not (Test-Path $savedLog)) { throw 'Missing log was not handled safely' }
    $form.Close(); [Windows.Forms.Application]::DoEvents()
    if ($script:UiThreadFailure) { throw $script:UiThreadFailure }
    Write-Host 'PASS [ui] Arabic/English forms, fonts, hidden preview tab, log export, progress, close guard, completion and font scope'
} finally { [Windows.Forms.Application]::remove_ThreadException($uiExceptionHandler); $form.Dispose() }
'@)
Invoke-Expression $source
