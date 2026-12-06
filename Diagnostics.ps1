param([string]$BambuDir = '')

if (-not (Get-Command Read-InstallManifest -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'Recovery-Core.ps1')
}

if (-not (Get-Command Get-CompatibilityInfo -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Compatibility.ps1') }

function Get-PeIdentity {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $reader = [IO.BinaryReader]::new($stream)
    try {
        if ($reader.ReadUInt16() -ne 0x5A4D) { return $null }
        $stream.Position = 0x3c; $pe = $reader.ReadUInt32()
        if ($pe + 0x54 -gt $stream.Length) { return $null }
        $stream.Position = $pe; if ($reader.ReadUInt32() -ne 0x4550) { return $null }
        $stream.Position = $pe + 8; $timestamp = $reader.ReadUInt32()
        $stream.Position = $pe + 0x50; $size = $reader.ReadUInt32()
        return @{ timestamp = $timestamp; size = $size }
    } finally { $reader.Dispose() }
}

function Get-AddonDiagnostics {
    param([string]$TargetDir)
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('BambuStudio-Arabic local diagnostics (schema 1)')
    $lines.Add('Add-on: 1.3.4-local / uncommitted testing build')
    $lines.Add('No account details, document text, custom terms, logs, or absolute paths are included.')
    $lines.Add('Latest recorded tested version: ' + (Get-CompatibilityInfo).latest_tested_version)
    if (-not $TargetDir -or -not (Test-Path -LiteralPath (Join-Path $TargetDir 'bambu-studio.exe'))) {
        $lines.Add('Installation: not found'); return ($lines -join "`r`n")
    }
    $versionInfo = Get-BambuVersionSummary $TargetDir
    $lines.Add('Installed Bambu Studio: ' + $versionInfo.installed)
    $lines.Add('Version compatibility: ' + $versionInfo.state)
    $lines.Add('This local revision still requires manual acceptance testing.')
    $dll = Join-Path $TargetDir 'BambuStudio.dll'
    $lines.Add('BambuStudio.dll SHA256: ' + $(if (Test-Path -LiteralPath $dll) { Get-FileSha256 $dll } else { 'missing' }))
    $hook = Join-Path $TargetDir 'dbgeng.dll'
    $lines.Add('Local dbgeng.dll SHA256: ' + $(if (Test-Path -LiteralPath $hook) { Get-FileSha256 $hook } else { 'absent (expected in Safe Mode)' }))
    $lines.Add('Pending operation journal: ' + $(if (Test-Path -LiteralPath (Join-Path $TargetDir '.arabic-transaction.json')) { 'present; next operation will attempt recovery' } else { 'none' }))
    $manifestPresent = Test-Path -LiteralPath (Get-ManifestPath $TargetDir)
    try {
        $manifest = Read-InstallManifest $TargetDir
        $lines.Add('Manifest: ' + $(if ($manifestPresent) { 'valid' } else { 'absent / manual copy installation' }))
        $lines.Add('Recorded mode: ' + $(if ($manifest.mode) { $manifest.mode } else { 'unknown' }))
        $changed = 0; $damaged = 0
        foreach ($rel in $manifest.created_files.Keys) {
            if ((Get-FileSha256 (Resolve-AddonPath $TargetDir $rel)) -ne $manifest.created_files[$rel]) { $changed++ }
        }
        foreach ($rel in $manifest.modified_files.Keys) {
            $record = $manifest.modified_files[$rel]
            if ((Get-FileSha256 ((Resolve-AddonPath $TargetDir $rel) + ([string]$record.backup_rel).Substring($rel.Length))) -ne $record.backup_sha256) { $damaged++ }
            if ((Get-FileSha256 (Resolve-AddonPath $TargetDir $rel)) -ne $record.patched_sha256) { $changed++ }
        }
        $lines.Add("Integrity: $changed changed/missing tracked files; $damaged damaged/missing backups")
    } catch { $lines.Add('Manifest: invalid; recovery records preserved for manual review') }

    $statusPath = Join-Path $env:APPDATA 'BambuStudio\arabic_runtime_status.ini'
    $status = @{}
    if (Test-Path -LiteralPath $statusPath) {
        foreach ($line in (Get-Content -LiteralPath $statusPath -Encoding UTF8)) {
            if ($line -match '^([a-z_]+)=([A-Za-z0-9_.-]+)$') { $status[$Matches[1]] = $Matches[2] }
        }
    }
    $verified = $false
    try {
        $proc = Get-Process -Id ([int]$status.process_id) -ErrorAction Stop
        $identity = Get-PeIdentity $dll
        $recordedTime = [DateTime]::FromFileTimeUtc([long]$status.time_utc_filetime)
        $verified = $status.schema_version -eq '1' -and $proc.ProcessName -eq 'bambu-studio' -and
            [IO.Path]::GetFullPath((Split-Path -Parent $proc.Path)).TrimEnd('\') -ieq [IO.Path]::GetFullPath($TargetDir).TrimEnd('\') -and
            $identity -and [uint32]$status.module_timestamp -eq $identity.timestamp -and [uint32]$status.module_size -eq $identity.size -and
            $recordedTime -ge $proc.StartTime.ToUniversalTime() -and $recordedTime -le [DateTime]::UtcNow.AddMinutes(1)
    } catch { $verified = $false }
    if ($verified) {
        $lines.Add('Runtime report: verified for the currently running selected installation')
        foreach ($cap in @('hooks_enabled', 'language_support', 'ui_shaping', 'text_tool', 'native_fonts')) {
            $value = if ($status.hooks_enabled -eq '1' -and $status[$cap] -eq '1') { 'active' } else { 'unavailable/disabled' }
            $lines.Add("$cap`: $value")
        }
    } else {
        $lines.Add('Runtime capabilities: unverified (launch the selected installation with this DLL; stale/other-install reports are ignored)')
    }
    return ($lines -join "`r`n")
}

if ($MyInvocation.InvocationName -ne '.') { Get-AddonDiagnostics $BambuDir }
