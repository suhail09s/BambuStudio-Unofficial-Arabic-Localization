$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$Root = $repo
$tokens = $null; $parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'Install-Arabic.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'Installer parse errors' }
foreach ($fn in $ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] }) { Invoke-Expression $fn.Extent.Text }
$temp = Join-Path ([IO.Path]::GetTempPath()) ('bambu_safe_' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temp) | Out-Null
try {
    $source = Join-Path $repo 'translations\BambuStudio.mo'
    $full = Join-Path $temp 'full.mo'; $safe = Join-Path $temp 'safe.mo'
    [void](Export-CustomizedMo -SrcMo $source -DstMo $full -Replacer $null)
    if ((Get-FileHash -LiteralPath $full).Hash -ne (Get-FileHash -LiteralPath $source).Hash) { throw 'Full Mode bytes changed' }
    $keys = Read-ImGuiAsciiSet
    $choices = @{ plate = @{ option = 'custom'; custom = 'اختبار لوح / اختبار ألواح' } }
    $replacer = Build-KeywordReplacer (Read-GlossaryData) $choices
    [void](Export-CustomizedMo -SrcMo $source -DstMo $safe -Replacer $replacer -KeepEnglishKeys $keys)
    & python -X utf8 -B (Join-Path $repo 'tests\test_safe_mode_catalog.py') --installer-catalog $safe
    if ($LASTEXITCODE -ne 0) { throw 'Customized Safe Mode catalog failed' }
    $fixture = Join-Path $temp 'fixture.mo'; $out = Join-Path $temp 'fixture-safe.mo'
    & python -X utf8 -B (Join-Path $repo 'tests\test_safe_mode_catalog.py') --write-fixture $fixture
    if ($LASTEXITCODE -ne 0) { throw 'Fixture creation failed' }
    [void]$keys.Add('%1$d plate')
    [void](Export-CustomizedMo -SrcMo $fixture -DstMo $out -Replacer $null -KeepEnglishKeys $keys)
    & python -X utf8 -B (Join-Path $repo 'tests\test_safe_mode_catalog.py') --check-fixture $out
    if ($LASTEXITCODE -ne 0) { throw 'Safe Mode context/plural fixture failed' }
    $Root = Join-Path $temp 'incomplete-package'; [IO.Directory]::CreateDirectory($Root) | Out-Null
    $failed = $false; try { [void](Read-ImGuiAsciiSet) } catch { $failed = $true }
    if (-not $failed) { throw 'Missing fallback list was silently accepted' }
    [IO.File]::WriteAllText((Join-Path $Root 'imgui_ascii_keys.json'), '{bad')
    $failed = $false; try { [void](Read-ImGuiAsciiSet) } catch { $failed = $true }
    if (-not $failed) { throw 'Corrupt fallback list was silently accepted' }
    Write-Host 'PASS [safe installer] English overrides customization; Full Mode unchanged; missing/corrupt fallback data rejected'
} finally {
    $Root = $repo
    $resolved = [IO.Path]::GetFullPath($temp)
    if ($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\') -and (Split-Path -Leaf $resolved) -match '^bambu_safe_[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
