[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$InstallPath,
    [IO.FileStream]$MaintenanceLock
)
$ErrorActionPreference = 'Stop'
$install = [IO.Path]::GetFullPath($InstallPath).TrimEnd([IO.Path]::DirectorySeparatorChar)
$versions = Join-Path $install 'versions'
function Assert-PlainPath([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "保留链接路径：$Path" }
}
function Read-Version([string]$Path) {
    Assert-PlainPath $Path
    $value = [IO.File]::ReadAllText($Path).Trim()
    if ($value -cnotmatch '^[0-9a-f]{32}$') { throw '版本指针无效，取消清理' }
    return $value
}
function Test-ValidatedPackage([string]$Directory) {
    Assert-PlainPath $Directory
    foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
        $file = Join-Path $Directory $name
        Assert-PlainPath $file
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $false }
    }
    return [IO.File]::ReadAllText((Join-Path $Directory 'deployment-smoke.log')) -match '(smoke test|Home first frame): PASS'
}
$ownedLock = $null
try {
    # 拒绝安装目录沿途的 junction，清理只处理 versions 的直接 GUID 子目录。
    $ancestor = $install
    while ($ancestor) { Assert-PlainPath $ancestor; $ancestor = [IO.Path]::GetDirectoryName($ancestor) }
    Assert-PlainPath $versions
    $lockPath = Join-Path $install '.runtime-maintenance.lock'
    Assert-PlainPath $lockPath
    if ($MaintenanceLock) {
        if (-not $MaintenanceLock.CanWrite -or -not $MaintenanceLock.Name.Equals($lockPath,[StringComparison]::OrdinalIgnoreCase)) { throw '程序维护锁不匹配' }
    } else {
        $ownedLock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    }
    $current = Read-Version (Join-Path $install 'current.txt')
    if (-not (Test-ValidatedPackage (Join-Path $versions $current))) { throw '当前程序未通过启动验证，取消清理' }
    $keep = @($current)
    $previousPointer = Join-Path $install ('.previous-' + $current)
    if (Test-Path -LiteralPath $previousPointer) {
        $previous = Read-Version $previousPointer
        if ($previous -eq $current) { throw '回退指针指向当前版本，取消清理' }
        if (-not (Test-ValidatedPackage (Join-Path $versions $previous))) { throw '无法确认可回退版本，取消清理' }
        $keep += $previous
    } elseif (@(Get-ChildItem -LiteralPath $versions -Directory -Force | Where-Object { $_.Name -cmatch '^[0-9a-f]{32}$' -and $_.Name -ne $current }).Count) {
        throw '存在其他版本但缺少回退指针，取消清理'
    }
    $removed = 0; $retained = 0; $freed = 0L
    foreach ($candidate in Get-ChildItem -LiteralPath $versions -Directory -Force) {
        if ($candidate.Name -cnotmatch '^[0-9a-f]{32}$' -or $candidate.Name -in $keep) { continue }
        $handles = [Collections.Generic.List[IO.FileStream]]::new()
        try {
            $target = [IO.Path]::GetFullPath($candidate.FullName)
            if (-not [IO.Path]::GetDirectoryName($target).Equals($versions,[StringComparison]::OrdinalIgnoreCase)) { throw '清理目标越界' }
            Assert-PlainPath $target
            # 旧程序若曾自行保存玩家数据，整目录保留，绝不当作缓存清理。
            foreach ($name in @('resources','user','deck','replay')) {
                if (Test-Path -LiteralPath (Join-Path $target $name)) { throw '版本目录中含资源或玩家数据' }
            }
            $receipt = Join-Path $install ('.cleanup-' + $candidate.Name + '.txt')
            $resuming = (Test-Path -LiteralPath $receipt) -and (Read-Version $receipt) -eq $candidate.Name
            if (-not $resuming -and -not (Test-ValidatedPackage $target)) { throw '不是已验证的程序版本' }
            $files = [Collections.Generic.List[IO.FileInfo]]::new()
            $directories = [Collections.Generic.List[string]]::new()
            $pending = [Collections.Generic.Stack[string]]::new(); $pending.Push($target)
            while ($pending.Count) {
                $directory = $pending.Pop(); $directories.Add($directory)
                foreach ($entry in Get-ChildItem -LiteralPath $directory -Force) {
                    Assert-PlainPath $entry.FullName
                    if ($entry.PSIsContainer) { $pending.Push($entry.FullName) } else { $files.Add($entry) }
                }
            }
            $executableNames = @($files | Where-Object Extension -eq '.exe' | ForEach-Object Name)
            $processes = Get-CimInstance -Query 'SELECT Name,ExecutablePath,ProcessId FROM Win32_Process'
            foreach ($process in $processes) {
                if ($process.ExecutablePath) {
                    if ($process.ExecutablePath.StartsWith($target + '\',[StringComparison]::OrdinalIgnoreCase)) { throw '版本仍有进程运行' }
                } elseif ($process.Name -in $executableNames) { throw '无法确认同名进程所在版本' }
            }
            if (-not $PSCmdlet.ShouldProcess($target,'清理不再使用的旧程序版本')) { continue }
            # 所有文件先取得排他的读写占用，再进行任何删除。旧进程或文件占用会在此提前失败。
            # 保留 Delete 共享以允许标记删除；持有句柄期间阻止新进程读取/加载这些 EXE、DLL。
            foreach ($file in $files) {
                if (-not $file.FullName.StartsWith($target + '\',[StringComparison]::OrdinalIgnoreCase)) { throw '程序文件路径越界' }
                $handles.Add([IO.File]::Open($file.FullName,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::Delete))
            }
            if ((Read-Version (Join-Path $install 'current.txt')) -ne $current) { throw '当前版本已变化，取消本次清理' }
            [IO.File]::WriteAllText($receipt,$candidate.Name,[Text.UTF8Encoding]::new($false))
            foreach ($file in $files) { [IO.File]::Delete($file.FullName) }
            foreach ($handle in $handles) { $handle.Dispose() }; $handles.Clear()
            # 只删除已检查过的空目录；不递归删除，出现新增文件时保留剩余目录。
            foreach ($directory in $directories | Sort-Object Length -Descending) { [IO.Directory]::Delete($directory,$false) }
            [IO.File]::Delete($receipt)
            $obsoletePointer = Join-Path $install ('.previous-' + $candidate.Name)
            Assert-PlainPath $obsoletePointer
            if (Test-Path -LiteralPath $obsoletePointer) { [IO.File]::Delete($obsoletePointer) }
            $removed++; $freed += ($files | Measure-Object Length -Sum).Sum
        } catch {
            $retained++
            Write-Warning "保留程序版本 $($candidate.Name)：$($_.Exception.Message)"
        } finally { foreach ($handle in $handles) { $handle.Dispose() } }
    }
    Write-Output "旧程序清理：删除 $removed 个版本，释放 $([math]::Round($freed/1MB,1)) MB；额外保留 $retained 个版本。"
} catch {
    # 清理失败不能影响已经成功安装的版本，也不能降级为无保护删除。
    Write-Warning "跳过旧程序清理：$($_.Exception.Message)"
} finally { if ($ownedLock) { $ownedLock.Dispose() } }
