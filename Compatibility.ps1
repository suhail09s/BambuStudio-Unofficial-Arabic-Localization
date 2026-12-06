function Convert-BambuVersion {
    param([string]$Value)
    if ($Value -match '(?<!\d)(\d+)\.(\d+)\.(\d+)\.(\d+)(?!\d)') {
        $parts = 1..4 | ForEach-Object { ([int]$Matches[$_]).ToString('00', [Globalization.CultureInfo]::InvariantCulture) }
        return ($parts -join '.')
    }
    return ''
}

function Get-CompatibilityInfo {
    $path = Join-Path $PSScriptRoot 'compatibility.json'
    $info = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($info.schema_version -ne 1 -or -not (Convert-BambuVersion $info.latest_tested_version) -or
        $info.tested_versions -notcontains $info.latest_tested_version) { throw 'Invalid compatibility metadata.' }
    return $info
}

function Get-BambuVersionSummary {
    param([string]$TargetDir)
    $info = Get-CompatibilityInfo
    $installed = Get-BambuAppVersion $TargetDir
    $normalized = Convert-BambuVersion $installed
    $state = if (-not $TargetDir -or -not (Test-Path -LiteralPath (Join-Path $TargetDir 'bambu-studio.exe'))) { 'not-found' }
        elseif (-not $normalized) { 'unknown' }
        elseif ($info.tested_versions -contains $normalized) { 'tested' }
        elseif ([version]$normalized -gt [version]$info.latest_tested_version) { 'newer-untested' }
        else { 'untested' }
    return [pscustomobject]@{ installed = $(if ($normalized) { $normalized } else { 'unknown' }); latest_tested = $info.latest_tested_version; state = $state }
}
