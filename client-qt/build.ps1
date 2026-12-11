param(
    [string]$QtPath,
    [ValidateSet('Debug', 'Release')][string]$Configuration = 'Release',
    [switch]$Deploy,
    [string]$DeployPath,
    [string]$DataRoot
)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $QtPath) { $QtPath = Join-Path $repoRoot 'build/qt-sdk/6.8.3/msvc2022_64' }
$QtPath = (Resolve-Path -LiteralPath $QtPath).Path
$buildPath = Join-Path $repoRoot 'build/sidera-main'
& cmake -S $repoRoot -B $buildPath -G 'Visual Studio 17 2022' -A x64 "-DCMAKE_PREFIX_PATH=$QtPath" -DBUILD_TESTING=ON
if ($LASTEXITCODE -ne 0) { throw 'Qt 客户端配置失败' }
& cmake --build $buildPath --config $Configuration --parallel 4
if ($LASTEXITCODE -ne 0) { throw 'Qt 客户端构建失败' }

# 只修改当前进程的 DLL 搜索路径，退出时恢复。
$originalPath = $env:PATH
$originalPlatform = $env:QT_QPA_PLATFORM
$originalBackend = $env:QT_QUICK_BACKEND
$originalData = $env:YGO_ENGINE_TEST_DATA
if (-not $DataRoot) { $DataRoot = $repoRoot }
try {
    $env:PATH = (Join-Path $QtPath 'bin') + ';' + $env:PATH
    $env:QT_QPA_PLATFORM = 'offscreen'
    $env:QT_QUICK_BACKEND = 'software'
    if (Test-Path -LiteralPath (Join-Path $DataRoot 'cards.cdb')) { $env:YGO_ENGINE_TEST_DATA = $DataRoot }
    & ctest --test-dir $buildPath -C $Configuration --output-on-failure
    if ($LASTEXITCODE -ne 0) { throw 'Qt 客户端测试失败；详情见 build/sidera-main/Testing/Temporary/LastTest.log 和 ui-test-results.txt' }
    & (Join-Path $repoRoot 'tests/runtime_publish_test.ps1')
    if ($Deploy) {
        if (-not $DeployPath) { $DeployPath = Join-Path $repoRoot 'build/sideraygo-portable' }
        $installPath = [System.IO.Path]::GetFullPath($DeployPath)
        $packageVersion = [guid]::NewGuid().ToString('N')
        # 先在新目录构建并验证，永不覆盖当前窗口使用的 EXE/DLL。
        $deployPath = Join-Path $installPath ('.package-' + $packageVersion)
        New-Item -ItemType Directory -Path $deployPath -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $buildPath "$Configuration/SideraYGO.exe") -Destination $deployPath
        Copy-Item -LiteralPath (Join-Path $buildPath "$Configuration/SideraEngine.exe") -Destination $deployPath
        & (Join-Path $QtPath 'bin/windeployqt.exe') "--$($Configuration.ToLowerInvariant())" --no-translations --verbose 0 --qmldir (Join-Path $PSScriptRoot 'qml') --dir $deployPath (Join-Path $deployPath 'SideraYGO.exe')
        if ($LASTEXITCODE -ne 0) { throw 'Qt 运行库部署失败' }
        # windeployqt 默认只带 Windows 显示插件；离屏验收使用同版本插件。
        $offscreenName = if ($Configuration -eq 'Debug') { 'qoffscreend.dll' } else { 'qoffscreen.dll' }
        Copy-Item -LiteralPath (Join-Path $QtPath "plugins/platforms/$offscreenName") -Destination (Join-Path $deployPath 'platforms')
        & (Join-Path $repoRoot 'tools/windows/package-notices.ps1') -RepositoryRoot $repoRoot -QtPath $QtPath -Destination $deployPath
        $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
        $visualStudioPath = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        $redistRoot = Join-Path $visualStudioPath 'VC/Redist/MSVC'
        $redistVersion = Get-ChildItem -LiteralPath $redistRoot -Directory |
            Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
            Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
        if (-not $redistVersion) { throw '找不到 MSVC 运行库，不能生成独立运行目录' }
        $crtPath = Join-Path $redistVersion.FullName 'x64/Microsoft.VC143.CRT'
        Get-ChildItem -LiteralPath $crtPath -Filter '*.dll' | Copy-Item -Destination $deployPath
        # 用独立进程和干净的 DLL/插件搜索环境检查完整运行包，防止 SDK 掩盖漏打包。
        $probe = [System.Diagnostics.ProcessStartInfo]::new()
        $probe.FileName = Join-Path $deployPath 'SideraYGO.exe'
        $probe.WorkingDirectory = $deployPath
        $probe.UseShellExecute = $false
        $probe.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $probe.CreateNoWindow = $true
        $probe.RedirectStandardError = $true
        $probe.Arguments = '--smoke-test --data-root "' + $DataRoot + '"'
        $probe.EnvironmentVariables['QT_QPA_FONTDIR'] = Join-Path $env:SystemRoot 'Fonts'
        $probe.EnvironmentVariables['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot"
        foreach ($name in @('QT_PLUGIN_PATH', 'QT_QPA_PLATFORM_PLUGIN_PATH', 'QML_IMPORT_PATH', 'QML2_IMPORT_PATH')) {
            $probe.EnvironmentVariables.Remove($name)
        }
        if (-not (Test-Path -LiteralPath (Join-Path $DataRoot 'cards.cdb'))) {
            $probe.Arguments = '--home-smoke-test --data-root "' + $DataRoot + '"'
        }
        $process = [System.Diagnostics.Process]::Start($probe)
        if (-not $process.WaitForExit(30000)) {
            $process.Kill()
            throw '独立运行包启动检查超时'
        }
        $probeOutput = $process.StandardError.ReadToEnd()
        $probeOutput | Set-Content -LiteralPath (Join-Path $deployPath 'deployment-smoke.log') -Encoding utf8
        if ($process.ExitCode -ne 0) { throw "独立运行包启动失败：$probeOutput" }
        Write-Output $probeOutput
        & (Join-Path $repoRoot 'tools/windows/publish-runtime.ps1') -StagingPath $deployPath -InstallPath $installPath -Version $packageVersion
        $launcher = Join-Path $repoRoot 'SideraYGO.exe'
        $builtLauncher = Join-Path $buildPath "$Configuration/SideraLauncher.exe"
        if (-not (Test-Path -LiteralPath $launcher) -or (Get-FileHash -LiteralPath $launcher).Hash -ne (Get-FileHash -LiteralPath $builtLauncher).Hash) {
            Copy-Item -LiteralPath $builtLauncher -Destination $launcher
        }
        Write-Output "可运行入口：$launcher；程序版本：$installPath/versions/$packageVersion/SideraYGO.exe"
    }
} finally {
    $env:PATH = $originalPath
    $env:QT_QPA_PLATFORM = $originalPlatform
    $env:QT_QUICK_BACKEND = $originalBackend
    $env:YGO_ENGINE_TEST_DATA = $originalData
}
