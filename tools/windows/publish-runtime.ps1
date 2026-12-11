param(
    [Parameter(Mandatory)][string]$StagingPath,
    [Parameter(Mandatory)][string]$InstallPath,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Version
)
$ErrorActionPreference = 'Stop'
$install = [IO.Path]::GetFullPath($InstallPath).TrimEnd([IO.Path]::DirectorySeparatorChar)
$staging = (Resolve-Path -LiteralPath $StagingPath).Path
$expected = Join-Path $install ('.package-' + $Version)
if (-not $staging.Equals($expected, [StringComparison]::OrdinalIgnoreCase)) { throw '运行包暂存路径不属于目标安装目录' }
$versions = Join-Path $install 'versions'
$destination = Join-Path $versions $Version
foreach ($path in @($install, $staging, $versions, (Join-Path $install 'current.txt'), (Join-Path $install '.runtime-maintenance.lock'))) {
    $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "运行包路径不能是链接：$path" }
}
foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
    if (-not (Test-Path -LiteralPath (Join-Path $staging $name) -PathType Leaf)) { throw "运行包缺少 $name" }
}
if (Test-Path -LiteralPath $destination) { throw '程序版本目录已存在，禁止覆盖' }
New-Item -ItemType Directory -Path $versions -Force | Out-Null
$maintenanceLock = [IO.File]::Open((Join-Path $install '.runtime-maintenance.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
# 源与目标均已核对为安装目录内的固定相对路径；旧版文件与玩家数据不移动。
Move-Item -LiteralPath $staging -Destination $destination
$pointer = Join-Path $install 'current.txt'
$nextPointer = Join-Path $install ('.current-' + $Version)
[IO.File]::WriteAllText($nextPointer, $Version + "`n", [Text.UTF8Encoding]::new($false))
if (Test-Path -LiteralPath $pointer) {
    # 原子切换一个小指针；保留上一个指针以便回退。
    [IO.File]::Replace($nextPointer, $pointer, (Join-Path $install ('.previous-' + $Version)), $true)
} else {
    [IO.File]::Move($nextPointer, $pointer)
}
# 兼容 CI 的固定诊断日志路径，不触碰旧版 EXE/DLL。
Copy-Item -LiteralPath (Join-Path $destination 'deployment-smoke.log') -Destination (Join-Path $install 'deployment-smoke.log')
Write-Output "程序已切换到 $Version；正在运行的旧窗口不受影响。"
& (Join-Path $PSScriptRoot 'cleanup-runtime.ps1') -InstallPath $install -MaintenanceLock $maintenanceLock
} finally { $maintenanceLock.Dispose() }
