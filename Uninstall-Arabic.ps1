param([string]$BambuDir = "", [switch]$Silent, [switch]$Force)
$ErrorActionPreference = "Stop"
# BEGIN_GENERATED_RECOVERY_CORE
# Shared recovery engine. Embedded verbatim in the standalone uninstaller by
# tools/sync_recovery_core.py; do not edit the generated embedded copy.
$script:ArabicTransaction = $null
$script:RecoveryLock = $null
$script:RecoveryWarnings = @()

function Get-FileSha256 {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Add-RecoveryWarning {
    param([string]$Message)
    $script:RecoveryWarnings += $Message
    Write-Warning $Message
}

function Test-PathWithin {
    param([string]$Path, [string]$Parent)
    $p = [IO.Path]::GetFullPath($Path)
    $r = [IO.Path]::GetFullPath($Parent).TrimEnd('\')
    return $p.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Resolve-AddonPath {
    param([string]$TargetDir, [string]$RelPath)
    $rel = $RelPath.Replace('/', '\')
    $allowed = @('dbgeng.dll', 'version.dll', 'bambu_arabic.ini',
        'resources\i18n\ar\BambuStudio.mo', 'resources\i18n\tr\BambuStudio.mo',
        'resources\fonts\NotoSansArabic-Regular.ttf', 'resources\fonts\NotoSansArabic-Bold.ttf',
        'resources\web\data\text.js', 'resources\web\device_page_html\js\i18n.js',
        'resources\web\device_page_html\locales\ar.js',
        'resources\web\device_page_html\locales\ar_SA.js',
        'resources\web\device_page_html\locales\tr_TR.js')
    if ($allowed -notcontains $rel -and $rel -notmatch '^resources\\hms\\hms_(ar|tr)_[A-Za-z0-9_.-]+\.json$') {
        throw "Unrecognized recovery path '$RelPath'. No files were removed."
    }
    $full = [IO.Path]::GetFullPath((Join-Path $TargetDir $rel))
    if (-not (Test-PathWithin $full $TargetDir)) { throw 'Recovery path escapes installation folder.' }
    # A junction inside the selected installation must not redirect elevated writes.
    $node = Split-Path -Parent $full
    while (Test-PathWithin $node $TargetDir) {
        if ((Test-Path -LiteralPath $node) -and ((Get-Item -LiteralPath $node -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Recovery path contains a junction: $node"
        }
        $node = Split-Path -Parent $node
    }
    return $full
}

function Set-AtomicBytes {
    param([string]$Path, [byte[]]$Bytes)
    $dir = Split-Path -Parent $Path
    [IO.Directory]::CreateDirectory($dir) | Out-Null
    $temp = Join-Path $dir ('.arabic-write-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        $stream = [IO.FileStream]::new($temp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $stream.Write($Bytes, 0, $Bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
        if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temp, $Path) }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
}

function Get-BytesSha256 {
    param([byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Save-RecoveryJournal {
    $tx = $script:ArabicTransaction
    $json = $tx | ConvertTo-Json -Depth 8
    Set-AtomicBytes $tx.journal ([Text.UTF8Encoding]::new($false).GetBytes($json))
}

function Register-RecoveryWrite {
    param([string]$Path, [string]$AfterHash)
    $tx = $script:ArabicTransaction
    if (-not $tx) { return }
    $full = [IO.Path]::GetFullPath($Path)
    if (Test-PathWithin $full $tx.stage) { return }
    if (-not (Test-PathWithin $full $tx.target) -and -not (Test-PathWithin $full $tx.profile)) {
        throw "Transaction write outside installation/profile: $full"
    }
    $entry = $tx.files | Where-Object { $_.path -ieq $full } | Select-Object -First 1
    if (-not $entry) {
        $before = Get-FileSha256 $full
        $name = '{0}.bin' -f $tx.files.Count
        if ($before) {
            Set-AtomicBytes (Join-Path $tx.stage $name) ([IO.File]::ReadAllBytes($full))
            if ((Get-FileSha256 (Join-Path $tx.stage $name)) -ne $before) { throw 'Recovery snapshot hash mismatch.' }
        }
        $entry = @{ path = $full; before_sha256 = $before; snapshot = $name; after_sha256 = $before }
        $tx.files += $entry
    }
    $current = Get-FileSha256 $full
    if ($current -ne $entry.after_sha256) { throw "File changed during installation: $full" }
    $entry.after_sha256 = $AfterHash
    # Persist intent before modifying the destination, including its expected result.
    Save-RecoveryJournal
}

function Write-ManagedBytes {
    param([string]$Path, [byte[]]$Bytes)
    Register-RecoveryWrite $Path (Get-BytesSha256 $Bytes)
    Set-AtomicBytes $Path $Bytes
}

function Write-ManagedText {
    param([string]$Path, [string]$Text)
    Write-ManagedBytes $Path ([Text.UTF8Encoding]::new($false).GetBytes($Text))
}

function Copy-ManagedFile {
    param([string]$Source, [string]$Destination)
    Write-ManagedBytes $Destination ([IO.File]::ReadAllBytes($Source))
}

function Remove-ManagedFile {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Register-RecoveryWrite $Path ''
        Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
    }
}

function Clear-RecoveryJournal {
    param($Transaction)
    # No recursive deletion: only snapshots listed in this validated journal.
    foreach ($f in $Transaction.files) {
        $p = Join-Path $Transaction.stage $f.snapshot
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    foreach ($temp in (Get-ChildItem -LiteralPath $Transaction.stage -File -Force -ErrorAction SilentlyContinue)) {
        if ($temp.Name -match '^(\.catalog-[a-f0-9]{32}\.tmp|\.defaults\.tmp|\.arabic-write-[a-f0-9]{32}\.tmp)$') {
            Remove-Item -LiteralPath $temp.FullName -Force
        }
    }
    if ((Test-Path -LiteralPath $Transaction.stage) -and -not (Get-ChildItem -LiteralPath $Transaction.stage -Force)) {
        Remove-Item -LiteralPath $Transaction.stage -Force
    }
    Remove-Item -LiteralPath $Transaction.journal -Force
}

function Restore-RecoveryJournal {
    param([string]$TargetDir)
    $journal = Join-Path $TargetDir '.arabic-transaction.json'
    if (-not (Test-Path -LiteralPath $journal)) { return }
    try { $tx = Get-Content -LiteralPath $journal -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw "Unreadable recovery journal. Preserve '$journal' for manual recovery." }
    $profile = Join-Path $env:APPDATA 'BambuStudio'
    if ($tx.schema_version -ne 1 -or $tx.target -ine [IO.Path]::GetFullPath($TargetDir) -or
        $tx.profile -ine [IO.Path]::GetFullPath($profile) -or $tx.journal -ine $journal -or
        (Split-Path -Leaf $tx.stage) -notmatch '^\.arabic-recovery-[a-f0-9]{32}$' -or
        (Split-Path -Parent $tx.stage) -ine $tx.target) { throw 'Recovery journal belongs to a different folder/profile or is invalid.' }
    if ((Get-Item -LiteralPath $tx.stage -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Recovery snapshots cannot be a junction.' }
    foreach ($f in $tx.files) {
        if ($f.snapshot -notmatch '^\d+\.bin$' -or
            (-not (Test-PathWithin $f.path $tx.target) -and -not (Test-PathWithin $f.path $tx.profile))) { throw 'Invalid recovery journal path.' }
        if ($tx.phase -eq 'committed') { continue }
        if ($f.before_sha256 -and ((Get-FileSha256 (Join-Path $tx.stage $f.snapshot)) -ne $f.before_sha256)) {
            throw "Damaged transaction snapshot for '$($f.path)'; recovery records retained."
        }
        $current = Get-FileSha256 $f.path
        if ($current -ne $f.after_sha256 -and $current -ne $f.before_sha256) {
            throw "File changed outside the interrupted operation: '$($f.path)'. Recovery records retained."
        }
    }
    if ($tx.phase -eq 'committed') { Clear-RecoveryJournal $tx; return }
    $files = @($tx.files)
    for ($i = $files.Count - 1; $i -ge 0; $i--) {
        $f = $files[$i]
        if ((Get-FileSha256 $f.path) -eq $f.before_sha256) { continue }
        if ($f.before_sha256) { Set-AtomicBytes $f.path ([IO.File]::ReadAllBytes((Join-Path $tx.stage $f.snapshot))) }
        elseif (Test-Path -LiteralPath $f.path) { Remove-Item -LiteralPath $f.path -Force }
    }
    Clear-RecoveryJournal $tx
}

function Protect-RecoveryDirectory {
    param([string]$Path)
    # Snapshots may include a private application configuration. Do not inherit
    # broad read access from Program Files or a shared portable installation.
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    foreach ($sid in @($identity, [Security.Principal.SecurityIdentifier]::new('S-1-5-18'), [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))) {
        $rule = [Security.AccessControl.FileSystemAccessRule]::new($sid, [Security.AccessControl.FileSystemRights]::FullControl,
            ([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit),
            [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    if (-not (Get-Acl -LiteralPath $Path).AreAccessRulesProtected) {
        throw 'Private snapshot permissions could not be established; no snapshots were written.'
    }
}

function Clear-BrokenTransactionArtifacts {
    param([string]$TargetDir)
    $target = [IO.Path]::GetFullPath($TargetDir)
    $lockPath = Join-Path $target '.arabic-operation.lock'
    $lock = [IO.FileStream]::new($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
    try {
        $journal = Join-Path $target '.arabic-transaction.json'
        if (Test-Path -LiteralPath $journal) { Remove-Item -LiteralPath $journal -Force }
        foreach ($dir in @(Get-ChildItem -LiteralPath $target -Directory -Filter '.arabic-recovery-*' -Force -ErrorAction SilentlyContinue)) {
            if (-not ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                Remove-Item -LiteralPath $dir.FullName -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } finally { $lock.Dispose() }
}

function Start-AddonTransaction {
    param([string]$TargetDir, [switch]$Force)
    if ($script:ArabicTransaction) { throw 'Another add-on operation is in progress.' }
    $script:RecoveryWarnings = @()
    $target = [IO.Path]::GetFullPath($TargetDir)
    try {
        $script:RecoveryLock = [IO.FileStream]::new((Join-Path $target '.arabic-operation.lock'), [IO.FileMode]::OpenOrCreate,
            [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
        try {
            Restore-RecoveryJournal $target
        } catch {
            if (-not $Force) { throw }
            $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null
            Clear-BrokenTransactionArtifacts $target
            $script:RecoveryLock = [IO.FileStream]::new((Join-Path $target '.arabic-operation.lock'), [IO.FileMode]::OpenOrCreate,
                [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
        }
        $stage = Join-Path $target ('.arabic-recovery-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($stage) | Out-Null
        Protect-RecoveryDirectory $stage
        $script:ArabicTransaction = @{ schema_version = 1; target = $target; profile = [IO.Path]::GetFullPath((Join-Path $env:APPDATA 'BambuStudio'));
            journal = (Join-Path $target '.arabic-transaction.json'); stage = $stage; files = @() }
        Save-RecoveryJournal
    } catch {
        $script:ArabicTransaction = $null
        if ($script:RecoveryLock) { $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null }
        throw
    }
}

function Complete-AddonTransaction {
    $tx = $script:ArabicTransaction
    $tx.phase = 'committed'
    Save-RecoveryJournal
    $script:ArabicTransaction = $null
    try { Clear-RecoveryJournal $tx } catch { Add-RecoveryWarning 'Operation committed; transaction cleanup will retry on the next operation.' }
    finally { if ($script:RecoveryLock) { $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null } }
}

function Undo-AddonTransaction {
    $tx = $script:ArabicTransaction
    $script:ArabicTransaction = $null
    try { if ($tx) { Restore-RecoveryJournal $tx.target } }
    finally { if ($script:RecoveryLock) { $script:RecoveryLock.Dispose(); $script:RecoveryLock = $null } }
}

function Get-BambuAppVersion {
    param([string]$TargetDir)
    try {
        $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $TargetDir 'bambu-studio.exe'))
        foreach ($value in @($vi.FileVersion, $vi.ProductVersion)) {
            if ($value -match '(?<!\d)(\d+)\.(\d+)\.(\d+)\.(\d+)(?!\d)') {
                return ((1..4 | ForEach-Object { ([int]$Matches[$_]).ToString('00', [Globalization.CultureInfo]::InvariantCulture) }) -join '.')
            }
        }
    } catch {}
    return 'unknown'
}

function Test-IsOurHookDll {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    return [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($Path)).Contains('BambuStudio-Arabic runtime hook')
}

function Get-ManifestPath { param([string]$TargetDir) return (Join-Path $TargetDir 'arabic_manifest.json') }
function Convert-PsObjToHashtable {
    param($Obj)
    $map = @{}
    if ($Obj) { foreach ($p in $Obj.PSObject.Properties) { $map[$p.Name] = $p.Value } }
    return $map
}

function Read-InstallManifest {
    param([string]$TargetDir)
    $m = @{ schema_version = 2; addon_version = '1.5.1'; bambu_version = ''; bambu_dll_sha256 = ''; mode = ''; created_files = @{}; modified_files = @{} }
    $path = Get-ManifestPath $TargetDir
    if (-not (Test-Path -LiteralPath $path)) { return $m }
    try {
        $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($raw.schema_version -notin @(1, 2)) { throw 'Unsupported manifest schema.' }
        if ($raw.mode -and $raw.mode -notin @('full', 'safe_nodll')) { throw 'Invalid installation mode.' }
        $m.bambu_version = [string]$raw.bambu_version; $m.mode = [string]$raw.mode
        if ($raw.bambu_dll_sha256 -and [string]$raw.bambu_dll_sha256 -match '^[a-fA-F0-9]{64}$') {
            $m.bambu_dll_sha256 = [string]$raw.bambu_dll_sha256
        }
        foreach ($p in $raw.created_files.PSObject.Properties) {
            [void](Resolve-AddonPath $TargetDir $p.Name)
            if ([string]$p.Value -notmatch '^[a-fA-F0-9]{64}$') { throw 'Invalid created-file hash.' }
            $m.created_files[$p.Name] = [string]$p.Value
        }
        foreach ($p in $raw.modified_files.PSObject.Properties) {
            [void](Resolve-AddonPath $TargetDir $p.Name)
            $entry = Convert-PsObjToHashtable $p.Value
            if ($entry.backup_rel -notin @(($p.Name + '.bak'), ($p.Name + '.pre_arabic_bak')) -or
                $entry.backup_sha256 -notmatch '^[a-fA-F0-9]{64}$' -or $entry.patched_sha256 -notmatch '^[a-fA-F0-9]{64}$') { throw 'Invalid backup record.' }
            $m.modified_files[$p.Name] = $entry
        }
    } catch { throw "Invalid recovery manifest '$path': $($_.Exception.Message). All recovery files were preserved." }
    return $m
}

function Write-InstallManifest {
    param([string]$TargetDir, [hashtable]$Manifest)
    Write-ManagedText (Get-ManifestPath $TargetDir) (($Manifest | ConvertTo-Json -Depth 8) + "`r`n")
}

function Remove-OwnedFileIfSafe {
    param([string]$TargetDir, [string]$RelPath, [hashtable]$Manifest, [bool]$RequireHashMatch = $true, [bool]$AllowHookSignature = $false)
    $full = Resolve-AddonPath $TargetDir $RelPath
    if ($Manifest.created_files.ContainsKey($RelPath)) {
        $current = Get-FileSha256 $full
        if (-not $current -or $current -eq [string]$Manifest.created_files[$RelPath]) {
            Remove-ManagedFile $full
            $Manifest.created_files.Remove($RelPath)
        } else { Add-RecoveryWarning "Preserved changed file: $RelPath" }
    } elseif ($AllowHookSignature -and (Test-IsOurHookDll $full)) {
        Remove-ManagedFile $full
    }
}

function Prepare-ModifiedFileBackup {
    param([string]$TargetDir, [string]$RelPath, [string]$BackupSuffix, [hashtable]$Manifest, [string]$BambuVersion, [bool]$IsMarkerFile = $false)
    $target = Resolve-AddonPath $TargetDir $RelPath
    $bak = $target + $BackupSuffix
    $prev = $Manifest.modified_files[$RelPath]
    $res = @{ target = $target; bak = $bak; existed = $false; backup_rel = ($RelPath + $BackupSuffix); backup_sha = '' }
    if ($prev) {
        if (-not (Test-Path -LiteralPath $bak) -or (Get-FileSha256 $bak) -ne [string]$prev.backup_sha256) {
            throw "Missing or changed backup for '$RelPath'. Preserve recovery files and repair the backup before reinstalling."
        }
        if (-not (Test-Path -LiteralPath $target) -or (Get-FileSha256 $target) -eq [string]$prev.patched_sha256) {
            $res.existed = $true; $res.backup_sha = [string]$prev.backup_sha256
            return $res
        }
    } elseif (Test-Path -LiteralPath $bak) {
        throw "Untracked backup '$bak' was preserved. Review or move it before reinstalling."
    }
    if (Test-Path -LiteralPath $target) {
        Copy-ManagedFile $target $bak
        $res.existed = $true; $res.backup_sha = Get-FileSha256 $bak
    }
    return $res
}

function Publish-AddonBytes {
    param([string]$TargetDir, [string]$RelPath, [byte[]]$Bytes, [hashtable]$Manifest, [string]$BambuVersion)
    $target = Resolve-AddonPath $TargetDir $RelPath
    $owned = $Manifest.created_files.ContainsKey($RelPath) -and
        ((Get-FileSha256 $target) -eq [string]$Manifest.created_files[$RelPath] -or -not (Test-Path -LiteralPath $target))
    if ($owned) {
        Write-ManagedBytes $target $Bytes
        $Manifest.created_files[$RelPath] = Get-FileSha256 $target
    } else {
        $info = Prepare-ModifiedFileBackup $TargetDir $RelPath '.pre_arabic_bak' $Manifest $BambuVersion
        Write-ManagedBytes $target $Bytes
        if ($info.existed) {
            $Manifest.modified_files[$RelPath] = @{ backup_rel = $info.backup_rel; backup_sha256 = $info.backup_sha;
                patched_sha256 = (Get-FileSha256 $target); bambu_version = $BambuVersion }
            $Manifest.created_files.Remove($RelPath)
        } else { $Manifest.created_files[$RelPath] = Get-FileSha256 $target }
    }
}

function Restore-ModifiedFileBackup {
    param([string]$TargetDir, [string]$RelPath, [string]$BackupSuffix, [hashtable]$Manifest, [string]$CurrentBambuVersion, [bool]$StripMarkersFallback = $false)
    $target = Resolve-AddonPath $TargetDir $RelPath
    $bak = $target + $BackupSuffix
    $prev = $Manifest.modified_files[$RelPath]
    if ($prev) {
        if ((Get-FileSha256 $bak) -ne [string]$prev.backup_sha256) {
            Add-RecoveryWarning "Preserved recovery record for missing/changed backup: $RelPath"
            return
        }
        $curSha = Get-FileSha256 $target
        $sameVersion = (-not $prev.bambu_version -or $prev.bambu_version -eq 'unknown' -or $prev.bambu_version -eq $CurrentBambuVersion)
        if ($sameVersion -and (-not $curSha -or $curSha -eq [string]$prev.patched_sha256)) {
            Copy-ManagedFile $bak $target
            Remove-ManagedFile $bak
            $Manifest.modified_files.Remove($RelPath)
            return
        }
        # Never replace another tool's edits or newer app files with an older backup.
        if ($StripMarkersFallback -and $curSha) {
            $raw = [IO.File]::ReadAllText($target, [Text.Encoding]::UTF8)
            $pattern = '(?s)\s*// BEGIN_BAMBU_ARABIC.*?// END_BAMBU_ARABIC\s*'
            if ($raw -match $pattern) { Write-ManagedText $target (([regex]::Replace($raw, $pattern, "`n")).TrimEnd() + "`n") }
        }
        Add-RecoveryWarning "Preserved backup and record for changed/newer file: $RelPath"
    } elseif ($Manifest.created_files.ContainsKey($RelPath)) {
        Remove-OwnedFileIfSafe $TargetDir $RelPath $Manifest
    } elseif (Test-Path -LiteralPath $bak) {
        Add-RecoveryWarning "Untracked backup preserved for manual review: $RelPath"
    }
}

function Get-BambuConfPath { return (Join-Path $env:APPDATA 'BambuStudio\BambuStudio.conf') }
function Set-BambuLanguageConf {
    param([bool]$UseArabic = $true, [string]$LangCode = '')
    if (-not $UseArabic) { return }
    $path = Get-BambuConfPath
    if (-not (Test-Path -LiteralPath $path)) { return }
    $raw = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    if ($raw -notmatch '"language"\s*:\s*"([^"]*)"') { return }
    $state = "$path.pre_arabic_lang"
    if (-not (Test-Path -LiteralPath $state) -and $Matches[1] -notmatch '^ar(?:_|$)') { Write-ManagedText $state $Matches[1] }
    if (-not (Test-Path -LiteralPath "$path.pre_arabic_bak")) { Copy-ManagedFile $path "$path.pre_arabic_bak" }
    $lang = if ($LangCode) { $LangCode } else { 'ar' }
    if ($lang -notmatch '^[A-Za-z_]+$') { throw 'Invalid language code.' }
    Write-ManagedText $path ([regex]::Replace($raw, '"language"\s*:\s*"[^"]*"', "`"language`": `"$lang`""))
}

function Restore-BambuLanguageConf {
    $path = Get-BambuConfPath
    if (-not (Test-Path -LiteralPath $path)) { return }
    $state = "$path.pre_arabic_lang"; $bak = "$path.pre_arabic_bak"; $orig = ''
    if (Test-Path -LiteralPath $state) { $orig = [IO.File]::ReadAllText($state).Trim() }
    elseif (Test-Path -LiteralPath $bak) {
        if ([IO.File]::ReadAllText($bak) -match '"language"\s*:\s*"([^"]*)"') { $orig = $Matches[1] }
    }
    if ($orig -notmatch '^[A-Za-z_]+$' -or $orig -match '^ar(?:_|$)') { $orig = 'en_GB' }
    $raw = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    if ($raw -match '"language"\s*:\s*"(ar(?:_[A-Za-z]+)?|tr_TR|tr)"') {
        Write-ManagedText $path ([regex]::Replace($raw, '"language"\s*:\s*"[^"]*"', "`"language`": `"$orig`""))
    }
    Remove-ManagedFile $state; Remove-ManagedFile $bak
}

function Test-BambuRunningInDir {
    param([string]$TargetDir)
    if (-not $TargetDir) { return $false }
    $exe = Join-Path $TargetDir 'bambu-studio.exe'
    if ((Test-Path -LiteralPath $exe) -and (Get-Item -LiteralPath $exe).Length -lt 1024) { return $false }
    foreach ($p in Get-Process -Name 'bambu-studio' -ErrorAction SilentlyContinue) {
        try {
            if (-not $p.Path -or [IO.Path]::GetFullPath((Split-Path -Parent $p.Path)).TrimEnd('\') -ieq [IO.Path]::GetFullPath($TargetDir).TrimEnd('\')) { return $true }
        } catch { return $true }
    }
    return $false
}

function Test-IsOurMoFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        if ($bytes.Length -lt 28) { return $false }
        $le = ($bytes[0] -eq 0xDE -and $bytes[1] -eq 0x12 -and $bytes[2] -eq 0x04 -and $bytes[3] -eq 0x95)
        $be = ($bytes[0] -eq 0x95 -and $bytes[1] -eq 0x04 -and $bytes[2] -eq 0x12 -and $bytes[3] -eq 0xDE)
        if (-not ($le -or $be)) { return $false }
        $text = [Text.Encoding]::UTF8.GetString($bytes)
        return ($text.Contains('Language: ar') -and ($text.Contains('nplurals=6') -or $text.Contains('BambuStudio')))
    } catch { return $false }
}

function Test-IsOurFontFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        if ($bytes.Length -lt 64) { return $false }
        $ttf = ($bytes[0] -eq 0 -and $bytes[1] -eq 1 -and $bytes[2] -eq 0 -and $bytes[3] -eq 0)
        $otf = ($bytes[0] -eq 0x4F -and $bytes[1] -eq 0x54 -and $bytes[2] -eq 0x54 -and $bytes[3] -eq 0x4F)
        if (-not ($ttf -or $otf)) { return $false }
        $ascii = [Text.Encoding]::ASCII.GetString($bytes)
        if ($ascii.Contains('NotoSansArabic') -or $ascii.Contains('Noto Sans Arabic')) { return $true }
        $u16 = [Text.Encoding]::BigEndianUnicode.GetString($bytes)
        return $u16.Contains('Noto Sans Arabic')
    } catch { return $false }
}

function Test-IsOurAddonFile {
    param([string]$Path, [string]$Kind)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
        switch ($Kind) {
            'ini' { return ($text.Contains('font_scale=') -and $text.Contains('bidi_shaping=')) }
            'web_locale' { return ($text.Contains('Generated by BambuStudio-Arabic') -or $text -match 'BBL\.i18n\.register\("ar(?:_SA)?"') }
            'hms_ar' { return ($text -match '"ar"\s*:\s*\{') }
            'marker' { return ($text -match '// BEGIN_BAMBU_ARABIC') }
        }
    } catch {}
    return $false
}

function Remove-EmptyDirectorySafe {
    param([string]$DirPath)
    if (-not (Test-Path -LiteralPath $DirPath -PathType Container)) { return }
    try {
        if ((Get-Item -LiteralPath $DirPath -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
        if (@(Get-ChildItem -LiteralPath $DirPath -Force -ErrorAction SilentlyContinue).Count -eq 0) {
            Remove-Item -LiteralPath $DirPath -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Strip-AddonMarkersFromFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    $pattern = '(?s)\s*// BEGIN_BAMBU_ARABIC.*?// END_BAMBU_ARABIC\s*'
    if ($raw -match $pattern) {
        Write-ManagedText $Path (([regex]::Replace($raw, $pattern, "`n")).TrimEnd() + "`n")
        return $true
    }
    return $false
}

function Restore-OrCleanLegacyMarkerFile {
    param([string]$TargetDir, [string]$RelPath, [string]$BackupSuffix, [bool]$HadManifest, [bool]$Force)
    $target = Resolve-AddonPath $TargetDir $RelPath
    $bak = $target + $BackupSuffix
    $hasTarget = Test-Path -LiteralPath $target -PathType Leaf
    $hasBak = Test-Path -LiteralPath $bak -PathType Leaf
    $targetMarked = $hasTarget -and (Test-IsOurAddonFile $target 'marker')
    if (-not $hasTarget -and -not $hasBak) { return $false }
    if ($HadManifest -and -not $Force) { return $false }

    $changed = $false
    if ($hasBak) {
        $bakOk = $false
        try {
            $bakText = [IO.File]::ReadAllText($bak, [Text.Encoding]::UTF8)
            $bakOk = (-not [string]::IsNullOrWhiteSpace($bakText)) -and ($bakText -notmatch '// BEGIN_BAMBU_ARABIC') -and ($bakText -ne 'CORRUPT')
        } catch {}
        if ($bakOk -and ($targetMarked -or -not $hasTarget)) {
            Copy-ManagedFile $bak $target
            Remove-ManagedFile $bak
            return $true
        } elseif ($Force) {
            Remove-ManagedFile $bak
            $changed = $true
        }
    }
    if ($targetMarked) {
        if (Strip-AddonMarkersFromFile $target) { $changed = $true }
    }
    return $changed
}

function Get-DetectedLegacyLocalizationFiles {
    param([string]$TargetDir)
    $found = [Collections.Generic.List[string]]::new()
    if (-not $TargetDir -or -not (Test-Path -LiteralPath (Join-Path $TargetDir 'bambu-studio.exe'))) { return $found }
    foreach ($dll in @('dbgeng.dll', 'version.dll')) {
        if (Test-IsOurHookDll (Join-Path $TargetDir $dll)) { $found.Add($dll) }
    }
    if (Test-IsOurAddonFile (Join-Path $TargetDir 'bambu_arabic.ini') 'ini') { $found.Add('bambu_arabic.ini') }
    if (Test-IsOurMoFile (Join-Path $TargetDir 'resources\i18n\ar\BambuStudio.mo')) { $found.Add('resources\i18n\ar\BambuStudio.mo') }
    foreach ($fn in @('NotoSansArabic-Regular.ttf', 'NotoSansArabic-Bold.ttf')) {
        $rel = "resources\fonts\$fn"
        if (Test-IsOurFontFile (Join-Path $TargetDir $rel)) { $found.Add($rel) }
    }
    foreach ($loc in @('ar.js', 'ar_SA.js', 'tr_TR.js')) {
        $rel = "resources\web\device_page_html\locales\$loc"
        if (Test-IsOurAddonFile (Join-Path $TargetDir $rel) 'web_locale') { $found.Add($rel) }
    }
    foreach ($rel in @('resources\web\data\text.js', 'resources\web\device_page_html\js\i18n.js')) {
        $p = Join-Path $TargetDir $rel
        if ((Test-IsOurAddonFile $p 'marker') -or (Test-Path -LiteralPath "$p.bak")) { $found.Add($rel) }
    }
    $hmsDir = Join-Path $TargetDir 'resources\hms'
    if (Test-Path -LiteralPath $hmsDir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $hmsDir -Filter 'hms_ar_*.json' -File -ErrorAction SilentlyContinue)) {
            if (Test-IsOurAddonFile $f.FullName 'hms_ar') { $found.Add("resources\hms\$($f.Name)") }
        }
    }
    return $found
}

function Remove-LegacyLocalizationFiles {
    param([string]$TargetDir, [hashtable]$Manifest, [bool]$HadManifest, [bool]$Force)
    $cleanedAny = $false
    foreach ($dll in @('dbgeng.dll', 'version.dll')) {
        if (-not $Manifest.created_files.ContainsKey($dll) -or $Force) {
            $p = Resolve-AddonPath $TargetDir $dll
            if (Test-IsOurHookDll $p) {
                Remove-ManagedFile $p
                $Manifest.created_files.Remove($dll)
                $cleanedAny = $true
            }
        }
    }

    if (-not $Manifest.created_files.ContainsKey('bambu_arabic.ini') -and -not $Manifest.modified_files.ContainsKey('bambu_arabic.ini')) {
        $ini = Resolve-AddonPath $TargetDir 'bambu_arabic.ini'
        if (Test-IsOurAddonFile $ini 'ini') { Remove-ManagedFile $ini; $cleanedAny = $true }
        if (-not $HadManifest -or $Force) {
            if (Test-Path -LiteralPath "$ini.pre_arabic_bak") { Remove-ManagedFile "$ini.pre_arabic_bak"; $cleanedAny = $true }
        }
    }

    $arMoRel = 'resources\i18n\ar\BambuStudio.mo'
    if ((-not $Manifest.created_files.ContainsKey($arMoRel) -and -not $Manifest.modified_files.ContainsKey($arMoRel)) -or $Force) {
        $arMo = Resolve-AddonPath $TargetDir $arMoRel
        if (Test-IsOurMoFile $arMo) {
            Remove-ManagedFile $arMo
            $Manifest.created_files.Remove($arMoRel)
            $cleanedAny = $true
        }
        if ((-not $HadManifest -or $Force) -and (Test-Path -LiteralPath "$arMo.pre_arabic_bak") -and (Test-IsOurMoFile "$arMo.pre_arabic_bak")) {
            Remove-ManagedFile "$arMo.pre_arabic_bak"
            $cleanedAny = $true
        }
        Remove-EmptyDirectorySafe (Split-Path -Parent $arMo)
    }

    foreach ($fn in @('NotoSansArabic-Regular.ttf', 'NotoSansArabic-Bold.ttf')) {
        $rel = "resources\fonts\$fn"
        if ((-not $Manifest.created_files.ContainsKey($rel) -and -not $Manifest.modified_files.ContainsKey($rel)) -or $Force) {
            $p = Resolve-AddonPath $TargetDir $rel
            if (Test-IsOurFontFile $p) {
                Remove-ManagedFile $p
                $Manifest.created_files.Remove($rel)
                $cleanedAny = $true
            }
            if ((-not $HadManifest -or $Force) -and (Test-Path -LiteralPath "$p.pre_arabic_bak") -and (Test-IsOurFontFile "$p.pre_arabic_bak")) {
                Remove-ManagedFile "$p.pre_arabic_bak"
                $cleanedAny = $true
            }
        }
    }

    foreach ($code in @('ar', 'ar_SA')) {
        $rel = "resources\web\device_page_html\locales\$code.js"
        if ((-not $Manifest.created_files.ContainsKey($rel) -and -not $Manifest.modified_files.ContainsKey($rel)) -or $Force) {
            $p = Resolve-AddonPath $TargetDir $rel
            if (Test-IsOurAddonFile $p 'web_locale') {
                Remove-ManagedFile $p
                $Manifest.created_files.Remove($rel)
                $cleanedAny = $true
            }
            if ((-not $HadManifest -or $Force) -and (Test-Path -LiteralPath "$p.pre_arabic_bak") -and (Test-IsOurAddonFile "$p.pre_arabic_bak" 'web_locale')) {
                Remove-ManagedFile "$p.pre_arabic_bak"
                $cleanedAny = $true
            }
        }
    }

    $hmsDir = Join-Path $TargetDir 'resources\hms'
    if (Test-Path -LiteralPath $hmsDir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $hmsDir -Filter 'hms_ar_*.json' -File -ErrorAction SilentlyContinue)) {
            $rel = "resources\hms\$($f.Name)"
            if ((-not $Manifest.created_files.ContainsKey($rel) -and -not $Manifest.modified_files.ContainsKey($rel)) -or $Force) {
                if (Test-IsOurAddonFile $f.FullName 'hms_ar') {
                    Remove-ManagedFile $f.FullName
                    $Manifest.created_files.Remove($rel)
                    $cleanedAny = $true
                }
                if ((-not $HadManifest -or $Force) -and (Test-Path -LiteralPath "$($f.FullName).pre_arabic_bak") -and (Test-IsOurAddonFile "$($f.FullName).pre_arabic_bak" 'hms_ar')) {
                    Remove-ManagedFile "$($f.FullName).pre_arabic_bak"
                    $cleanedAny = $true
                }
            }
        }
    }

    foreach ($markerRel in @('resources\web\data\text.js', 'resources\web\device_page_html\js\i18n.js')) {
        if (-not $Manifest.modified_files.ContainsKey($markerRel) -or $Force) {
            if (Restore-OrCleanLegacyMarkerFile -TargetDir $TargetDir -RelPath $markerRel -BackupSuffix '.bak' -HadManifest $HadManifest -Force $Force) {
                $Manifest.modified_files.Remove($markerRel)
                $cleanedAny = $true
            }
        }
    }

    if (-not $HadManifest -or $Force) {
        $trDevRel = 'resources\web\device_page_html\locales\tr_TR.js'
        if (-not $Manifest.modified_files.ContainsKey($trDevRel) -or $Force) {
            $trDev = Resolve-AddonPath $TargetDir $trDevRel
            $trDevBak = "$trDev.pre_arabic_bak"
            if ((Test-Path -LiteralPath $trDevBak) -and (Test-IsOurAddonFile $trDev 'web_locale') -and -not (Test-IsOurAddonFile $trDevBak 'web_locale')) {
                Copy-ManagedFile $trDevBak $trDev
                Remove-ManagedFile $trDevBak
                $Manifest.modified_files.Remove($trDevRel)
                $cleanedAny = $true
            } elseif ($Force -and (Test-Path -LiteralPath $trDevBak)) {
                Remove-ManagedFile $trDevBak
                $Manifest.modified_files.Remove($trDevRel)
                $cleanedAny = $true
            }
        }

        $trMoRel = 'resources\i18n\tr\BambuStudio.mo'
        if (-not $Manifest.modified_files.ContainsKey($trMoRel) -or $Force) {
            $trMo = Resolve-AddonPath $TargetDir $trMoRel
            $trMoBak = "$trMo.pre_arabic_bak"
            if ((Test-Path -LiteralPath $trMoBak) -and (Test-IsOurMoFile $trMo) -and -not (Test-IsOurMoFile $trMoBak)) {
                Copy-ManagedFile $trMoBak $trMo
                Remove-ManagedFile $trMoBak
                $Manifest.modified_files.Remove($trMoRel)
                $cleanedAny = $true
            } elseif ((Test-IsOurMoFile $trMo) -and -not (Test-Path -LiteralPath $trMoBak)) {
                Add-RecoveryWarning "Manual Safe Mode catalog ($trMoRel) has no Turkish backup to restore."
            } elseif ($Force -and (Test-Path -LiteralPath $trMoBak)) {
                Remove-ManagedFile $trMoBak
                $Manifest.modified_files.Remove($trMoRel)
                $cleanedAny = $true
            }
        }
    }

    if ($Force) {
        # Discard any unresolved stale backup suffixes or created entries when user forced full cleanup.
        foreach ($rel in @($Manifest.modified_files.Keys)) {
            $entry = $Manifest.modified_files[$rel]
            $target = Resolve-AddonPath $TargetDir $rel
            $bak = $target + ([string]$entry.backup_rel).Substring($rel.Length)
            if (Test-Path -LiteralPath $bak) { Remove-ManagedFile $bak }
            $Manifest.modified_files.Remove($rel)
            $cleanedAny = $true
        }
    }
    return $cleanedAny
}

function Reset-ConflictingStateForForceInstall {
    param([string]$TargetDir, [hashtable]$Manifest, [bool]$UseSafeNoDll)
    foreach ($rel in @('resources\web\data\text.js', 'resources\web\device_page_html\js\i18n.js')) {
        $target = Resolve-AddonPath $TargetDir $rel
        $bak = "$target.bak"
        $prev = $Manifest.modified_files[$rel]
        $staleBak = ((Test-Path -LiteralPath $bak) -and (-not $prev -or ((Get-FileSha256 $bak) -ne [string]$prev.backup_sha256)))
        $missingExpectedBak = ($prev -and -not (Test-Path -LiteralPath $bak))
        if ($staleBak -or $missingExpectedBak) {
            [void](Restore-OrCleanLegacyMarkerFile -TargetDir $TargetDir -RelPath $rel -BackupSuffix '.bak' -HadManifest $false -Force $true)
            $Manifest.modified_files.Remove($rel)
        }
    }

    foreach ($rel in @('resources\i18n\tr\BambuStudio.mo', 'resources\web\device_page_html\locales\tr_TR.js',
        'resources\i18n\ar\BambuStudio.mo', 'resources\fonts\NotoSansArabic-Regular.ttf', 'resources\fonts\NotoSansArabic-Bold.ttf',
        'resources\web\device_page_html\locales\ar.js', 'resources\web\device_page_html\locales\ar_SA.js', 'bambu_arabic.ini')) {
        $target = Resolve-AddonPath $TargetDir $rel
        $bak = "$target.pre_arabic_bak"
        $prev = $Manifest.modified_files[$rel]
        $staleBak = ((Test-Path -LiteralPath $bak) -and (-not $prev -or ((Get-FileSha256 $bak) -ne [string]$prev.backup_sha256)))
        $missingExpectedBak = ($prev -and -not (Test-Path -LiteralPath $bak))
        if ($staleBak -or $missingExpectedBak) {
            if ($rel -eq 'resources\i18n\tr\BambuStudio.mo' -and (Test-Path -LiteralPath $bak) -and (Test-IsOurMoFile $target) -and -not (Test-IsOurMoFile $bak)) {
                Copy-ManagedFile $bak $target
            } elseif ($rel -eq 'resources\web\device_page_html\locales\tr_TR.js' -and (Test-Path -LiteralPath $bak) -and (Test-IsOurAddonFile $target 'web_locale') -and -not (Test-IsOurAddonFile $bak 'web_locale')) {
                Copy-ManagedFile $bak $target
            }
            if (Test-Path -LiteralPath $bak) { Remove-ManagedFile $bak }
            $Manifest.modified_files.Remove($rel)
        }
    }

    $hmsDir = Join-Path $TargetDir 'resources\hms'
    if (Test-Path -LiteralPath $hmsDir) {
        foreach ($bakFile in @(Get-ChildItem -LiteralPath $hmsDir -Filter 'hms_*.json.pre_arabic_bak' -File -ErrorAction SilentlyContinue)) {
            $rel = "resources\hms\$($bakFile.Name.Substring(0, $bakFile.Name.Length - '.pre_arabic_bak'.Length))"
            $prev = $Manifest.modified_files[$rel]
            if (-not $prev -or ((Get-FileSha256 $bakFile.FullName) -ne [string]$prev.backup_sha256)) {
                Remove-ManagedFile $bakFile.FullName
                $Manifest.modified_files.Remove($rel)
            }
        }
    }

    if (-not $UseSafeNoDll) {
        $dstDll = Resolve-AddonPath $TargetDir 'dbgeng.dll'
        if ((Test-Path -LiteralPath $dstDll) -and -not $Manifest.created_files.ContainsKey('dbgeng.dll') -and -not (Test-IsOurHookDll $dstDll)) {
            Remove-ManagedFile $dstDll
        }
    }
}

function Invoke-UninstallCore {
    param([string]$TargetDir, [switch]$Force)
    if (-not (Test-Path -LiteralPath (Join-Path $TargetDir 'bambu-studio.exe'))) { throw 'Bambu Studio not found.' }
    if (Test-BambuRunningInDir $TargetDir) { throw 'Close Bambu Studio before uninstalling.' }
    Start-AddonTransaction $TargetDir -Force:$Force
    try {
        $mPath = Get-ManifestPath $TargetDir
        $manifestExisted = Test-Path -LiteralPath $mPath
        try {
            $m = Read-InstallManifest $TargetDir
        } catch {
            if (-not $Force) { throw }
            if (Test-Path -LiteralPath $mPath) { Remove-ManagedFile $mPath }
            $m = @{ schema_version = 2; addon_version = '1.5.1'; bambu_version = ''; bambu_dll_sha256 = ''; mode = ''; created_files = @{}; modified_files = @{} }
            $manifestExisted = $false
        }
        $version = Get-BambuAppVersion $TargetDir
        foreach ($rel in @($m.modified_files.Keys)) {
            $entry = $m.modified_files[$rel]
            $suffix = ([string]$entry.backup_rel).Substring($rel.Length)
            Restore-ModifiedFileBackup $TargetDir $rel $suffix $m $version -StripMarkersFallback ($rel -in @('resources\web\data\text.js','resources\web\device_page_html\js\i18n.js'))
        }
        foreach ($rel in @($m.created_files.Keys)) { Remove-OwnedFileIfSafe $TargetDir $rel $m }
        $cleanedLegacy = Remove-LegacyLocalizationFiles -TargetDir $TargetDir -Manifest $m -HadManifest $manifestExisted -Force:$Force
        if (-not $Force -and ($m.created_files.Count -or $m.modified_files.Count)) { Write-InstallManifest $TargetDir $m }
        else { Remove-ManagedFile $mPath }
        $conf = Get-BambuConfPath
        $hasLangMarker = (Test-Path -LiteralPath "$conf.pre_arabic_lang") -or (Test-Path -LiteralPath "$conf.pre_arabic_bak")
        $confHasArabic = $false
        if (-not $hasLangMarker -and ($cleanedLegacy -or $Force) -and (Test-Path -LiteralPath $conf)) {
            try { $confHasArabic = ([IO.File]::ReadAllText($conf, [Text.Encoding]::UTF8) -match '"language"\s*:\s*"ar(?:_[A-Za-z]+)?"') } catch {}
        }
        if ($hasLangMarker -or $confHasArabic) { Restore-BambuLanguageConf }
        Complete-AddonTransaction
    } catch {
        $failure = $_
        try { Undo-AddonTransaction } catch { throw "Uninstall failed; recovery journal retained: $($_.Exception.Message)" }
        throw $failure
    }
}
# END_GENERATED_RECOVERY_CORE

$dir = $BambuDir
if (-not $dir) {
    foreach ($candidate in @((Join-Path $env:ProgramFiles 'Bambu Studio'), (Join-Path $env:LOCALAPPDATA 'Programs\Bambu Studio'))) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'bambu-studio.exe')) { $dir = $candidate; break }
    }
}
if (-not $dir -or -not (Test-Path -LiteralPath (Join-Path $dir 'bambu-studio.exe'))) { throw 'Bambu Studio not found. Pass -BambuDir.' }
if (Test-BambuRunningInDir $dir) { throw 'Close Bambu Studio before uninstalling.' }
$probe = Join-Path $dir ('.arabic-probe-' + [guid]::NewGuid().ToString('N'))
$writable = $false
try { [IO.File]::WriteAllText($probe, ''); Remove-Item -LiteralPath $probe; $writable = $true } catch {}
if (-not $writable) {
    $args = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -BambuDir `"$dir`" -Silent"
    if ($Force) { $args += " -Force" }
    $proc = Start-Process powershell.exe -Verb RunAs -ArgumentList $args -Wait -PassThru
    if ($proc.ExitCode -eq 0) { Restore-BambuLanguageConf }
    exit $proc.ExitCode
}
try {
    Invoke-UninstallCore $dir -Force:$Force
} catch {
    if ($Silent -or $Force) { throw }
    Write-Warning $_.Exception.Message
    $reply = Read-Host 'Verification or backup check failed. Force cleanup of detected localization files? (y/N)'
    if ($reply -match '^(y|yes)$') {
        Invoke-UninstallCore $dir -Force
    } else {
        throw
    }
}
if (-not $Silent) { Write-Host 'Uninstall finished. Changed files and uncertain backups remain recorded for review.' }
