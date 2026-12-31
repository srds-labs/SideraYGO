param(
    [string]$QtPath,
    [ValidateSet('Debug', 'Release')][string]$Configuration = 'Release',
    [switch]$Deploy,
    [string]$DeployPath,
    [string]$DataRoot,
    [string]$Focus,
    [switch]$Ninja,
    [string]$CompilerLauncher,
    [string]$ProbeCache,
    [Collections.IDictionary]$ValidationWorkers
)
$ErrorActionPreference = 'Stop'
if ($ValidationWorkers -and !$Deploy) { throw '并行验证需要独立运行包' }
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $QtPath) { $QtPath = Join-Path $repoRoot 'build/qt-sdk/6.8.3/msvc2022_64' }
$QtPath = (Resolve-Path -LiteralPath $QtPath).Path
$buildPath = Join-Path $repoRoot 'build/sidera-main'
$webpRoot = & (Join-Path $repoRoot 'tools/windows/prepare-webp.ps1') -QtPath $QtPath -BuildPath $buildPath
$configure = @('-S', $repoRoot, '-B', $buildPath, "-DCMAKE_PREFIX_PATH=$QtPath", '-DBUILD_TESTING=ON')
if ($Ninja) {
    $configure += '-G', 'Ninja Multi-Config', '-DCMAKE_C_COMPILER=cl', '-DCMAKE_CXX_COMPILER=cl'
    $configure += "-DCMAKE_C_COMPILER_LAUNCHER=$CompilerLauncher", "-DCMAKE_CXX_COMPILER_LAUNCHER=$CompilerLauncher"
} else {
    $configure += '-G', 'Visual Studio 17 2022', '-A', 'x64'
}
if ($Ninja -and $ProbeCache) {
    . "$repoRoot/tools/windows/cmake-probes.ps1"
    Invoke-SideraConfigure $configure $repoRoot $buildPath $QtPath $ProbeCache
} else {
    & cmake @configure
    if ($LASTEXITCODE -ne 0) { throw 'Qt 客户端配置失败' }
}
$targetArgs = @()
if ($Focus) {
    . (Join-Path $repoRoot 'tools/windows/focused-tests.ps1')
    $plan = @(Get-SideraTestPlan $buildPath $Configuration $Focus -BeforeBuild)
    if (!($plan | Where-Object { !$_.Target })) {
        $targetArgs = @('--target') + @($plan.Target | Sort-Object -Unique)
        if ($Deploy) { $targetArgs += 'SideraYGO', 'SideraLauncher' }
    }
}
$jobs = if ($Focus -and !$Ninja -and $env:GITHUB_ACTIONS -ne 'true') { 1 } else { 4 }
& cmake --build $buildPath --config $Configuration --parallel $jobs @targetArgs
if ($LASTEXITCODE -and $Ninja -and $CompilerLauncher) {
    # 仅编译阶段允许脱离缓存重试。任何测试、打包和启动失败均直接报错。
    Write-Warning '缓存构建失败，改用 MSVC 直接编译一次。'
    & cmake -S $repoRoot -B $buildPath -DCMAKE_C_COMPILER_LAUNCHER= -DCMAKE_CXX_COMPILER_LAUNCHER=
    if ($LASTEXITCODE) { throw '直接编译配置失败' }
    & cmake --build $buildPath --config $Configuration --parallel $jobs @targetArgs
}
if ($LASTEXITCODE -ne 0) { throw 'Qt 客户端构建失败' }

# 只修改当前进程的 DLL 搜索路径，退出时恢复。
$originalPath = $env:PATH
$originalPluginPath = $env:QT_PLUGIN_PATH
$originalPlatform = $env:QT_QPA_PLATFORM
$originalBackend = $env:QT_QUICK_BACKEND
$originalData = $env:YGO_ENGINE_TEST_DATA
if (-not $DataRoot) { $DataRoot = $repoRoot }
try {
    $env:PATH = (Join-Path $QtPath 'bin') + ';' + $env:PATH
    $env:QT_PLUGIN_PATH = (Join-Path $webpRoot 'plugins') + ';' + $originalPluginPath
    $env:QT_QPA_PLATFORM = 'offscreen'
    $env:QT_QUICK_BACKEND = 'software'
    if (Test-Path -LiteralPath (Join-Path $DataRoot 'cards.cdb')) { $env:YGO_ENGINE_TEST_DATA = $DataRoot }
    $regression = {
        if ($Focus) {
            $plan = @(Get-SideraTestPlan $buildPath $Configuration $Focus)
            Invoke-SideraTestPlan $plan $buildPath $Configuration
        } else {
            & ctest --test-dir $buildPath -C $Configuration --parallel 2 --output-on-failure --no-tests=error
            if ($LASTEXITCODE -ne 0) { throw 'Qt 客户端测试失败；详情见 build/sidera-main/Testing/Temporary/LastTest.log 和 ui-test-results.txt' }
        }
        if (!$Focus) { & (Join-Path $repoRoot 'tests/runtime_publish_test.ps1') }
    }
    if (!$ValidationWorkers) { & $regression }
    if ($Deploy) {
        if (-not $DeployPath) { $DeployPath = Join-Path $repoRoot 'build/sideraygo-portable' }
        $installPath = [System.IO.Path]::GetFullPath($DeployPath)
        $packageVersion = [guid]::NewGuid().ToString('N')
        # 先在新目录构建并验证，永不覆盖当前窗口使用的 EXE/DLL。
        $deployPath = Join-Path $installPath ('.package-' + $packageVersion)
        New-Item -ItemType Directory -Path $deployPath -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $buildPath "$Configuration/SideraYGO.exe") -Destination $deployPath
        Copy-Item -LiteralPath (Join-Path $buildPath "$Configuration/SideraEngine.exe") -Destination $deployPath
        # Release 下方已逐个复制运行库 DLL，开发者环境中的 Qt 还会额外打入整个安装器。
        $runtimeOptions = @(if ($Configuration -eq 'Release') { '--no-compiler-runtime' })
        & (Join-Path $QtPath 'bin/windeployqt.exe') "--$($Configuration.ToLowerInvariant())" @runtimeOptions --no-translations --verbose 0 --qmldir (Join-Path $PSScriptRoot 'qml') --dir $deployPath (Join-Path $deployPath 'SideraYGO.exe')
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
        $webpName = if ($Configuration -eq 'Debug') { 'qwebpd.dll' } else { 'qwebp.dll' }
        Copy-Item -LiteralPath (Join-Path $webpRoot "plugins/imageformats/$webpName") -Destination (Join-Path $deployPath 'imageformats') -Force
        if ($webpRoot -ne $QtPath) {
            $sbom = Join-Path $deployPath 'licenses/qt-sbom'
            New-Item -ItemType Directory -Path $sbom -Force | Out-Null
            Get-ChildItem -LiteralPath (Join-Path $webpRoot 'sbom') -File | Copy-Item -Destination $sbom
        }
        # 用独立进程和干净的 DLL/插件搜索环境检查完整运行包，防止 SDK 掩盖漏打包。
        $probe = [System.Diagnostics.ProcessStartInfo]::new()
        $probe.FileName = Join-Path $deployPath 'SideraYGO.exe'
        $probe.WorkingDirectory = $deployPath
        $probe.UseShellExecute = $false
        $probe.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $probe.CreateNoWindow = $true
        $probe.RedirectStandardError = $true
        $probe.Arguments = '--smoke-test --data-root "' + $DataRoot + '"'
        $probe.EnvironmentVariables['SIDERA_CHECK_WEBP'] = '1'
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
        if ([IO.File]::ReadAllText((Join-Path $installPath 'current.txt')).Trim() -cne $packageVersion) {
            throw '本地启动器未指向刚验证的程序版本'
        }
        $launcher = Join-Path $repoRoot 'SideraYGO.exe'
        $builtLauncher = Join-Path $buildPath "$Configuration/SideraLauncher.exe"
        if (-not (Test-Path -LiteralPath $launcher) -or (Get-FileHash -LiteralPath $launcher).Hash -ne (Get-FileHash -LiteralPath $builtLauncher).Hash) {
            Copy-Item -LiteralPath $builtLauncher -Destination $launcher
        }
        Write-Output "可运行入口：$launcher；程序版本：$installPath/versions/$packageVersion/SideraYGO.exe"
    }
    if ($ValidationWorkers) {
        . (Join-Path $repoRoot 'tools/windows/focused-tests.ps1')
        # 两种发行都在独立启动和版本指针校验通过后，全量跑一次 Python（含 MCP）。
        $ValidationWorkers.Python = New-SideraWorker './tests/package_regressions.py' @($packageVersion)
        # 仅候选构建在隔离托管机使用。完整保留同一进程内的用例顺序和 CTest 调度。
        Invoke-SideraParallel $ValidationWorkers {
            & $regression
            if ($Focus) { & (Join-Path $repoRoot 'tests/runtime_publish_test.ps1') }
        }
    }
} finally {
    $env:QT_PLUGIN_PATH = $originalPluginPath
    $env:PATH = $originalPath
    $env:QT_QPA_PLATFORM = $originalPlatform
    $env:QT_QUICK_BACKEND = $originalBackend
    $env:YGO_ENGINE_TEST_DATA = $originalData
}
