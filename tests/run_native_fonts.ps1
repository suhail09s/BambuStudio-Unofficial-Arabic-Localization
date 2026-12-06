param([string]$OriginalFontPath = '', [string]$OutputDir = '')
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$build = Join-Path $repo 'runtime_hook\build'
if (-not $OutputDir) { $OutputDir = Join-Path $build 'native-font-checks' }
[IO.Directory]::CreateDirectory($OutputDir) | Out-Null
if (-not $OriginalFontPath) {
    foreach ($candidate in @((Join-Path $repo 'upstream_BambuStudio\resources\fonts\HarmonyOS_Sans_SC_Regular.ttf'),
        (Join-Path ${env:ProgramFiles} 'Bambu Studio\resources\fonts\HarmonyOS_Sans_SC_Regular.ttf'))) {
        if (Test-Path -LiteralPath $candidate) { $OriginalFontPath = $candidate; break }
    }
}
if (-not $OriginalFontPath -or -not (Test-Path -LiteralPath $OriginalFontPath)) { throw 'Pass -OriginalFontPath pointing to the pinned Bambu HarmonyOS font.' }
$fonts = Join-Path $env:WINDIR 'Fonts'
$cases = @(
    @{ name='SegoeUI'; regular=(Join-Path $fonts 'segoeui.ttf'); bold=(Join-Path $fonts 'segoeuib.ttf'); scale='1.1' },
    @{ name='Tahoma'; regular=(Join-Path $fonts 'tahoma.ttf'); bold=(Join-Path $fonts 'tahomabd.ttf'); scale='1.1' },
    @{ name='Arial160'; regular=(Join-Path $fonts 'arial.ttf'); bold=(Join-Path $fonts 'arialbd.ttf'); scale='1.6' },
    @{ name='NotoNativeFallback'; regular=(Join-Path $repo 'assets\fonts\NotoSansArabic-Regular.ttf'); bold=(Join-Path $repo 'assets\fonts\NotoSansArabic-Bold.ttf'); scale='1.1' },
    @{ name='MissingNativeFallback'; regular=(Join-Path $OutputDir 'missing-regular.ttf'); bold=(Join-Path $OutputDir 'missing-bold.ttf'); scale='1.1' }
)
foreach ($case in $cases) {
    & (Join-Path $build 'test_native_fonts.exe') $case.regular $case.bold $OriginalFontPath `
        (Join-Path $build 'native_font_outside_caller.dll') (Join-Path $OutputDir ($case.name + '.png')) $case.scale
    if ($LASTEXITCODE -ne 0) { throw "Native font check failed: $($case.name) / $LASTEXITCODE" }
}
Write-Host 'All five native font presets/fallback checks passed.'
