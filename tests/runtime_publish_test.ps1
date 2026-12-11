$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$publisher = Join-Path $repo 'tools/windows/publish-runtime.ps1'
$fixture = Join-Path $repo ('build/runtime-publish-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixture -Force | Out-Null
function New-Package([string]$Version) {
    $path = Join-Path $fixture ('.package-' + $Version)
    New-Item -ItemType Directory -Path $path | Out-Null
    foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
        $content = if ($name -eq 'deployment-smoke.log') { 'Sidera YGO smoke test: PASS' } else { $Version }
        [IO.File]::WriteAllText((Join-Path $path $name), $content)
    }
    return $path
}
function Assert-Current([string]$Version) {
    if ((Get-Content -Raw (Join-Path $fixture 'current.txt')).Trim() -ne $Version) { throw '程序指针与预期不符' }
}
$first = [guid]::NewGuid().ToString('N')
& $publisher -StagingPath (New-Package $first) -InstallPath $fixture -Version $first
Assert-Current $first
$oldExecutable = Join-Path $fixture "versions/$first/SideraYGO.exe"
$oldLock = [IO.File]::Open($oldExecutable, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
try {
    $second = [guid]::NewGuid().ToString('N')
    & $publisher -StagingPath (New-Package $second) -InstallPath $fixture -Version $second
    Assert-Current $second
    if ([IO.File]::ReadAllText($oldExecutable) -ne $first) { throw '正在使用的旧版被修改' }
    Write-Output 'PASS: locked old executable stays unchanged while new version activates'
} finally { $oldLock.Dispose() }
$bad = [guid]::NewGuid().ToString('N')
$incomplete = Join-Path $fixture ('.package-' + $bad)
New-Item -ItemType Directory -Path $incomplete | Out-Null
$rejected = $false
try { & $publisher -StagingPath $incomplete -InstallPath $fixture -Version $bad } catch { $rejected = $true }
if (-not $rejected) { throw '不完整运行包被启用' }
Assert-Current $second
Write-Output 'PASS: incomplete package does not change current version'
$pointerLock = [IO.File]::Open((Join-Path $fixture 'current.txt'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
try {
    $third = [guid]::NewGuid().ToString('N');$rejected = $false
    try { & $publisher -StagingPath (New-Package $third) -InstallPath $fixture -Version $third } catch { $rejected = $true }
    if (-not $rejected) { throw '已锁定的指针应阻止切换' }
    Assert-Current $second
    Write-Output 'PASS: failed pointer switch preserves current version'
} finally { $pointerLock.Dispose() }

$cleaner = Join-Path $repo 'tools/windows/cleanup-runtime.ps1'
$playerDirectory = Join-Path $fixture 'resources/user/deck'
New-Item -ItemType Directory -Path $playerDirectory -Force | Out-Null
$playerFile = Join-Path $playerDirectory 'mine.ydk'
[IO.File]::WriteAllText($playerFile,'player data')
$fourth = [guid]::NewGuid().ToString('N')
& $publisher -StagingPath (New-Package $fourth) -InstallPath $fixture -Version $fourth
Assert-Current $fourth
if ((Get-Content (Join-Path $fixture ".previous-$fourth")).Trim() -ne $second) { throw '未保留真正上一个启用的版本' }
foreach ($deleted in @($first,$third)) {
    if (Test-Path (Join-Path $fixture "versions/$deleted")) { throw '多余程序版本未清理' }
}
if ([IO.File]::ReadAllText($playerFile) -ne 'player data') { throw '清理影响了玩家数据' }
Write-Output 'PASS: keeps current and last active version; removes surplus and unactivated packages; preserves player data'

$lockedExecutable = Join-Path $fixture "versions/$second/SideraYGO.exe"
$oldLock = [IO.File]::Open($lockedExecutable,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
try {
    $fifth = [guid]::NewGuid().ToString('N')
    & $publisher -StagingPath (New-Package $fifth) -InstallPath $fixture -Version $fifth
    foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
        if (-not (Test-Path (Join-Path $fixture "versions/$second/$name"))) { throw '占用版本被部分删除' }
    }
    Write-Output 'PASS: occupied surplus version is kept entirely'
} finally { $oldLock.Dispose() }
& $cleaner -InstallPath $fixture
if (Test-Path (Join-Path $fixture "versions/$second")) { throw '占用解除后未清理' }
Write-Output 'PASS: released surplus version is cleaned on next maintenance'

# 使用自己的隐藏 loopback 测试进程，不启动游戏窗口或接触玩家进程。
$testEngine = Join-Path $fixture "versions/$fourth/SideraEngine.exe"
Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32/PING.EXE') -Destination $testEngine
$helper = Start-Process -FilePath $testEngine -ArgumentList @('-t','127.0.0.1') -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $fixture 'helper.out') -RedirectStandardError (Join-Path $fixture 'helper.err')
try {
    if ($helper.HasExited) { throw '后台测试进程未保持运行' }
    $sixth = [guid]::NewGuid().ToString('N')
    & $publisher -StagingPath (New-Package $sixth) -InstallPath $fixture -Version $sixth
    if ($helper.HasExited -or -not (Test-Path $testEngine) -or -not (Test-Path (Join-Path $fixture "versions/$fourth/deployment-smoke.log"))) { throw '清理干扰了运行中的版本' }
    Write-Output 'PASS: actual background process survives cleanup with all version files retained'
} finally { if (-not $helper.HasExited) { $helper.Kill(); $helper.WaitForExit() }; $helper.Dispose() }
& $cleaner -InstallPath $fixture
if (Test-Path (Join-Path $fixture "versions/$fourth")) { throw '进程退出后未清理旧版' }
Write-Output 'PASS: exited process no longer prevents surplus-version cleanup'

$linked = [guid]::NewGuid().ToString('N')
$linkedPath = Join-Path $fixture "versions/$linked"
New-Item -ItemType Directory -Path $linkedPath | Out-Null
foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
    Copy-Item -LiteralPath (Join-Path $fixture "versions/$sixth/$name") -Destination $linkedPath
}
New-Item -ItemType Junction -Path (Join-Path $linkedPath 'external') -Target (Join-Path $fixture 'resources') | Out-Null
& $cleaner -InstallPath $fixture
if (-not (Test-Path (Join-Path $linkedPath 'SideraYGO.exe')) -or [IO.File]::ReadAllText($playerFile) -ne 'player data') { throw '清理跟随了目录链接' }
Write-Output 'PASS: directory links are not followed or partially cleaned'

$previousFile = Join-Path $fixture ".previous-$sixth"
[IO.File]::WriteAllText($previousFile,'../outside')
& $cleaner -InstallPath $fixture
foreach ($kept in @($sixth,$fifth,$linked)) {
    if (-not (Test-Path (Join-Path $fixture "versions/$kept/SideraYGO.exe"))) { throw '回退指针无效时仍删除了版本' }
}
[IO.File]::WriteAllText($previousFile,$fifth)
Write-Output 'PASS: invalid rollback pointer disables cleanup'

[IO.File]::Delete($previousFile)
& $cleaner -InstallPath $fixture
foreach ($kept in @($sixth,$fifth,$linked)) {
    if (-not (Test-Path (Join-Path $fixture "versions/$kept/SideraYGO.exe"))) { throw '回退指针缺失时仍删除了版本' }
}
[IO.File]::WriteAllText($previousFile,$fifth)
Write-Output 'PASS: missing rollback metadata preserves possible fallback versions'

$orphan = [guid]::NewGuid().ToString('N')
$orphanPath = Join-Path $fixture "versions/$orphan"
New-Item -ItemType Directory -Path $orphanPath | Out-Null
foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
    Copy-Item -LiteralPath (Join-Path $fixture "versions/$sixth/$name") -Destination $orphanPath
}
$maintenanceLock = [IO.File]::Open((Join-Path $fixture '.runtime-maintenance.lock'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    & $cleaner -InstallPath $fixture
    if (-not (Test-Path (Join-Path $orphanPath 'SideraYGO.exe'))) { throw '清理绕过了维护锁' }
} finally { $maintenanceLock.Dispose() }
Write-Output 'PASS: cleanup cannot race another publisher or maintenance run'
New-Item -ItemType Directory -Path (Join-Path $orphanPath 'deck') | Out-Null
[IO.File]::WriteAllText((Join-Path $orphanPath 'deck/private.ydk'),'player data')
& $cleaner -InstallPath $fixture
if (-not (Test-Path (Join-Path $orphanPath 'SideraYGO.exe')) -or [IO.File]::ReadAllText((Join-Path $orphanPath 'deck/private.ydk')) -ne 'player data') { throw '版本中的玩家数据被清理' }
Write-Output 'PASS: version with embedded player data is retained entirely'
