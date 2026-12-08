$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$Root = $repo
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'Install-Arabic.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Installer parse errors' }
foreach ($fn in $ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] }) { Invoke-Expression $fn.Extent.Text }
$temp = Join-Path ([IO.Path]::GetTempPath()) ('bambu_progress_test_' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temp) | Out-Null
$originalAppData = $env:APPDATA
$env:APPDATA = Join-Path $temp 'profile'
$script:updates = [Collections.Generic.List[object]]::new()
$script:launches = [Collections.Generic.List[object]]::new()
# Keep the actual hidden process and arguments; omit only UAC for fixture targets.
function Start-Process {
    param($FilePath, $Verb, $WindowStyle, $ArgumentList, [switch]$PassThru)
    $script:launches.Add(@{verb=$Verb; style=$WindowStyle; args=$ArgumentList})
    Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -WindowStyle $WindowStyle -ArgumentList $ArgumentList -PassThru
}
function Report-InstallProgress {
    param([int]$Percent, [string]$English, [string]$Arabic = '', [string]$ErrorText = '')
    $script:updates.Add(@{percent=$Percent; english=$English; arabic=$Arabic; error=$ErrorText})
}
try {
    $target = Join-Path $temp 'mock installation with spaces'
    [IO.Directory]::CreateDirectory($target) | Out-Null
    [IO.File]::WriteAllText((Join-Path $target 'bambu-studio.exe'), 'MOCK')
    $argsSafe = @('-BambuDir', "`"$target`"", '-Silent', '-SafeModeNoDll', '1', '-SetLanguageConfig', '0')
    $rc = Run-ElevatedAction $argsSafe
    if ($rc -ne 0) { throw "Hidden Safe Mode fixture failed: $rc" }
    if (-not (Test-Path (Join-Path $target 'resources\i18n\tr\BambuStudio.mo'))) { throw 'Hidden worker did not install its fixture' }
    if (-not ($script:updates | Where-Object { $_.percent -eq 100 })) { throw 'Completion status was not received' }
    if (-not ($script:updates | Where-Object { $_.percent -gt 2 -and $_.percent -lt 100 })) { throw 'No real installation stage updates were received' }
    if ($script:launches[0].verb -ne 'RunAs' -or $script:launches[0].style -ne 'Hidden' -or $script:launches[0].args -notmatch '-StatusFile') { throw 'Worker launch lost hidden/UAC/status arguments' }
    [IO.File]::WriteAllText((Join-Path $target 'dbgeng.dll'), 'UNRELATED')
    $caught = $false
    try { [void](Run-ElevatedAction @('-BambuDir', "`"$target`"", '-Silent', '-SafeModeNoDll', '0', '-SetLanguageConfig', '0')) }
    catch { $caught = $_.Exception.Message -match 'unrelated dbgeng.dll' }
    if (-not $caught) { throw 'Hidden worker error details were not returned to the installer' }
    if ([IO.File]::ReadAllText((Join-Path $target 'dbgeng.dll')) -ne 'UNRELATED') { throw 'Error recovery changed an unrelated DLL' }
    # Simulate dismissal of the Windows elevation dialog.
    function Start-Process { throw [ComponentModel.Win32Exception]::new(1223) }
    $caught = $false; try { [void](Run-ElevatedAction $argsSafe) } catch { $caught = $true }
    if (-not $caught) { throw 'Elevation cancellation was treated as success' }
    $bad = Join-Path $temp 'bad-status.json'
    [IO.File]::WriteAllText($bad, '{incomplete')
    if ($null -ne (Read-WorkerProgress $bad)) { throw 'Malformed progress data was accepted' }
    $launcher = Join-Path $temp 'launcher folder with spaces'
    [IO.Directory]::CreateDirectory($launcher) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'Install-Arabic.vbs') -Destination $launcher
    $probeScript = @'
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class HiddenLaunchProbe { [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr handle); }'
$visible = [HiddenLaunchProbe]::IsWindowVisible([HiddenLaunchProbe]::GetConsoleWindow())
$data = @{ visible = $visible; apartment = [Threading.Thread]::CurrentThread.GetApartmentState().ToString() } | ConvertTo-Json
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'probe.json'), $data)
'@
    [IO.File]::WriteAllText((Join-Path $launcher 'Install-Arabic.ps1'), $probeScript)
    & cscript.exe //nologo (Join-Path $launcher 'Install-Arabic.vbs')
    if ($LASTEXITCODE -ne 0) { throw 'Launcher failed' }
    $probe = Join-Path $launcher 'probe.json'
    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    while (-not (Test-Path -LiteralPath $probe) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100 }
    if (-not (Test-Path -LiteralPath $probe)) { throw 'Launcher did not run the PowerShell probe' }
    $observed = Get-Content -LiteralPath $probe -Raw | ConvertFrom-Json
    if ($observed.visible -or $observed.apartment -ne 'STA') { throw 'Launcher showed a console or lost STA mode' }
    $batLauncher = Join-Path $temp 'bat launcher with spaces'
    $batData = Join-Path $batLauncher 'data'
    [IO.Directory]::CreateDirectory($batData) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'Install-Arabic.bat') -Destination $batLauncher
    [IO.File]::WriteAllText((Join-Path $batData 'BambuStudio.mo'), 'MO')
    [IO.File]::WriteAllText((Join-Path $batData 'Install-Arabic.ps1'), $probeScript)
    cmd.exe /c "`"$(Join-Path $batLauncher 'Install-Arabic.bat')`""
    $batProbe = Join-Path $batData 'probe.json'
    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    while (-not (Test-Path -LiteralPath $batProbe) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100 }
    if (-not (Test-Path -LiteralPath $batProbe)) { throw 'Batch launcher did not run data\Install-Arabic.ps1' }
    $batObserved = Get-Content -LiteralPath $batProbe -Raw | ConvertFrom-Json
    if ($batObserved.visible -or $batObserved.apartment -ne 'STA') { throw 'Batch launcher showed a console or lost STA mode' }
    Write-Host 'PASS [progress] console-free launchers (.bat/.vbs), hidden real worker, stage updates, spaced paths, detailed errors, recovery and cancellation'

} finally {
    $env:APPDATA = $originalAppData
    $resolved = [IO.Path]::GetFullPath($temp)
    if ($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\') -and (Split-Path -Leaf $resolved) -match '^bambu_progress_test_[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
