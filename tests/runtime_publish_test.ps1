$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$publisher = Join-Path $repo 'tools/windows/publish-runtime.ps1'
$fixture = Join-Path $repo ('build/runtime-publish-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixture -Force | Out-Null
function New-Package([string]$Version) {
    $path = Join-Path $fixture ('.package-' + $Version)
    New-Item -ItemType Directory -Path $path | Out-Null
    foreach ($name in @('SideraYGO.exe','SideraEngine.exe','deployment-smoke.log')) {
        [IO.File]::WriteAllText((Join-Path $path $name), $Version)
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
