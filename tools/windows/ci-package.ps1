# GitHub 托管的 Windows 构建。仅复用按编译输入匹配的对象，重新链接、测试和打包。
#requires -Version 7.2
param(
    [string]$Focus,
    [string]$QtPath = './build/qt-sdk/6.8.3/msvc2022_64',
    [switch]$PrepareRelease,
    [ValidateRange(14,2147483647)][int]$BuildNumber,
    [switch]$Rehearsal
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$options = @{}
if ($PrepareRelease -or $BuildNumber) {
    . "$PSScriptRoot/focused-tests.ps1"
    if ($PrepareRelease) {
        [void][IO.Directory]::CreateDirectory("$root/build")
        Invoke-SideraParallel @{ Native = New-SideraWorker './tools/windows/prepare-dependencies.ps1' } {
            Push-Location "$root/build"
            try {
                python -m pip install aqtinstall==3.3.0
                if ($LASTEXITCODE) { throw "安装 aqt 失败，退出码 $LASTEXITCODE" }
                python -m aqt install-qt windows desktop 6.8.3 win64_msvc2022_64 -O qt-sdk
                if ($LASTEXITCODE) { throw "安装 Qt 失败，退出码 $LASTEXITCODE" }
            } finally { Pop-Location }
        }
        return
    }
    $candidate = @('-BuildNumber',"$BuildNumber",'-UseDownloadedPrevious')
    if ($Focus) { $candidate += '-HotfixTests',$Focus }
    if ($Rehearsal) { $candidate += '-Rehearsal' }
    $options.ValidationWorkers = [ordered]@{
        SignedUpdates = New-SideraWorker './tests/client_release_test.ps1'
        Candidate = New-SideraWorker './tools/windows/build-candidate.ps1' $candidate
    }
}
$vs = & "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe" -latest -version '[17,18)' -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw '需要 Visual Studio 2022 x64 工具链' }
& "$vs/Common7/Tools/Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
$env:VSLANG = '1033'
$env:SCCACHE_DIR = "$root/build/objects"
$env:SCCACHE_CACHE_SIZE = '512M'
$env:SCCACHE_IGNORE_SERVER_IO_ERROR = '1'
$tool = 'sccache-v0.22.0-x86_64-pc-windows-msvc'
$zip = "$root/build/$tool.zip"
$launcher = ''
try {
    if (!(Test-Path -LiteralPath $zip)) {
        Invoke-WebRequest "https://github.com/mozilla/sccache/releases/download/v0.22.0/$tool.zip" -OutFile $zip -TimeoutSec 30
    }
    if ((Get-FileHash -LiteralPath $zip).Hash -ne '4A66F4175D9492F1B8912113713A4656521F90B9B3CD0189E2CE0F5CCD16CE7D') {
        throw 'sccache 下载摘要不匹配'
    }
    Expand-Archive -LiteralPath $zip -DestinationPath "$root/build" -Force
    $exe = "$root/build/$tool/sccache.exe"
    & $exe --start-server
    if ($LASTEXITCODE) { throw 'sccache 启动失败' }
    $launcher = $exe
} catch {
    Write-Warning "本次直接用 MSVC 编译。$($_.Exception.Message)"
}
try {
    if ($env:GITHUB_ACTIONS -eq 'true') { $options.ProbeCache = "$env:SCCACHE_DIR/native-probes.txt" }
    & "$root/client-qt/build.ps1" -Ninja -CompilerLauncher $launcher -QtPath $QtPath -Deploy -Focus $Focus @options
} finally {
    if ($launcher) {
        $status = $LASTEXITCODE
        & $launcher --stop-server
        if ($LASTEXITCODE) { Write-Warning '编译缓存统计不可用' }
        $global:LASTEXITCODE = $status
    }
}
