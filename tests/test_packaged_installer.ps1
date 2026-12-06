$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$repo = Split-Path -Parent $PSScriptRoot
$zip = Join-Path $repo 'dist\BambuStudio-Arabic-Windows.zip'
$temp = Join-Path ([IO.Path]::GetTempPath()) ('bambu_ar_package_' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temp) | Out-Null
$oldAppData = $env:APPDATA
$env:APPDATA = Join-Path $temp 'profile'
try {
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        foreach ($entry in $archive.Entries) {
            $dest = [IO.Path]::GetFullPath((Join-Path $temp $entry.FullName))
            if (-not $dest.StartsWith([IO.Path]::GetFullPath($temp).TrimEnd('\') + '\')) { throw 'Unsafe package path' }
        }
    } finally { $archive.Dispose() }
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $temp)
    $package = Join-Path $temp 'BambuStudio-Arabic'
    $mock = Join-Path $temp 'mock-bambu'
    foreach ($dir in @($mock, (Join-Path $mock 'resources\i18n\tr'), (Join-Path $env:APPDATA 'BambuStudio'))) {
        [IO.Directory]::CreateDirectory($dir) | Out-Null
    }
    [IO.File]::WriteAllText((Join-Path $mock 'bambu-studio.exe'), 'MOCK')
    [IO.File]::WriteAllText((Join-Path $mock 'resources\i18n\tr\BambuStudio.mo'), 'ORIGINAL_TR')
    [IO.File]::WriteAllText((Join-Path $env:APPDATA 'BambuStudio\BambuStudio.conf'), '{"language":"fr_FR"}')
    foreach ($required in @('Install-Arabic.vbs','Recovery-Core.ps1','Compatibility.ps1','compatibility.json','Diagnostics.ps1',
        'docs\TESTING.md','docs\acceptance\Arabic-3D-Text-Acceptance.3mf','docs\acceptance\ACCEPTANCE.md')) {
        if (-not (Test-Path -LiteralPath (Join-Path $package $required))) { throw "Package missing $required" }
    }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $package 'Install-Arabic.ps1') -BambuDir $mock -Silent -SafeModeNoDll 0
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $mock 'dbgeng.dll'))) { throw 'Packaged Full Mode install failed' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $package 'Install-Arabic.ps1') -BambuDir $mock -Silent -SafeModeNoDll 1
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath (Join-Path $mock 'dbgeng.dll'))) { throw 'Packaged Safe Mode transition failed' }
    $report = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $package 'Install-Arabic.ps1') -BambuDir $mock -DiagnosticsOnly
    if ($LASTEXITCODE -ne 0 -or ($report -join "`n") -notmatch 'Latest recorded tested version:') { throw 'Packaged diagnostics failed' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $package 'Uninstall-Arabic.ps1') -BambuDir $mock -Silent
    if ($LASTEXITCODE -ne 0 -or [IO.File]::ReadAllText((Join-Path $mock 'resources\i18n\tr\BambuStudio.mo')) -ne 'ORIGINAL_TR') { throw 'Packaged uninstall did not restore Turkish' }
    if ((Get-Content -LiteralPath (Join-Path $env:APPDATA 'BambuStudio\BambuStudio.conf') -Raw) -notmatch 'fr_FR') { throw 'Packaged uninstall did not restore original language' }
    Write-Host 'PASS [package] extracted Full/Safe transition, diagnostics, dependencies, acceptance project and uninstall'
} finally {
    $env:APPDATA = $oldAppData
    $resolved = [IO.Path]::GetFullPath($temp)
    if ($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\') -and (Split-Path -Leaf $resolved) -match '^bambu_ar_package_[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
