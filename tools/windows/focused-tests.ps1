# 从 CTest 读取实际程序、QML 目录和环境，不在这里维护第二份测试清单。
function Get-SideraTestPlan([string]$BuildPath, [string]$Configuration, [string]$Focus, [switch]$BeforeBuild) {
    $json = & ctest --test-dir $BuildPath -C $Configuration --show-only=json-v1
    if ($LASTEXITCODE -ne 0) { throw '无法读取 CTest 清单' }
    $tests = ($json | ConvertFrom-Json).tests
    $plan = [ordered]@{}
    foreach ($entry in $Focus.Split(',')) {
        if ($entry.Trim() -cnotmatch '^([a-z0-9_]+)(?:/([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?))?$') {
            throw "测试选择无效：$entry"
        }
        $suite = $Matches[1]
        $case = $Matches[2]
        $test = $tests | Where-Object { $_.name -in @("sidera_client_$suite", "sidera_$suite") }
        if (!$test) { throw "没有找到测试组：$suite" }
        if (!$test.command -and !$BeforeBuild) { throw "测试程序尚未生成：$suite" }
        if (!$plan.Contains($suite)) {
            $plan[$suite] = [pscustomobject]@{
                Test = $test
                Target = if ($BeforeBuild) {
                    ($test.properties | Where-Object name -eq LABELS).value -cmatch '^target:\w+$' -replace '^target:', ''
                } else { [IO.Path]::GetFileNameWithoutExtension($test.command[0]) }
                Cases = @()
            }
        } elseif (!$case -or !$plan[$suite].Cases.Count) {
            throw "同一组不能重复指定整组和单项：$suite"
        }
        if ($case) { $plan[$suite].Cases += $case }
    }
    $plan.Values
}

function Invoke-SideraTestPlan($Plan, [string]$BuildPath, [string]$Configuration) {
    foreach ($item in $Plan) {
        $test = $item.Test
        if (!$item.Cases.Count) {
            & ctest --test-dir $BuildPath -C $Configuration -R "^$($test.name)$" --output-on-failure --no-tests=error
            if ($LASTEXITCODE -ne 0) { throw "$($test.name) 测试失败" }
            continue
        }
        # 单项测试保留原输入目录，使用独立日志，避免覆盖完整回归。
        $arguments = @()
        for ($i = 1; $i -lt $test.command.Count; ++$i) {
            if ($test.command[$i] -eq '-o') { ++$i; continue }
            $arguments += $test.command[$i]
        }
        # Quick Test 即使只指定一个函数也会实例化整个目录。能唯一定位时直接载入对应文件。
        if ($item.Target -eq 'sidera_client_ui_tests') {
            $dir = if ($arguments[0] -eq '-input') { $arguments[1] } else { Join-Path $PSScriptRoot '../../client-qt/tests/qml' }
            $files = @(Get-ChildItem -LiteralPath $dir -Filter 'tst_*.qml' -File)
            $sources = foreach ($case in $item.Cases) {
                $class = ($case -split '::')[0]
                $hits = @($files | Select-String -Pattern "\bname\s*:\s*[`"']$class[`"']" -List)
                if ($hits.Count -ne 1) { break }
                $hits[0].Path
            }
            if (@($sources).Count -eq $item.Cases.Count -and @($sources | Sort-Object -Unique).Count -eq 1) {
                $arguments = @('-input', @($sources)[0])
            }
        }
        $arguments += $item.Cases
        $saved = @{}
        $directory = ($test.properties | Where-Object name -eq WORKING_DIRECTORY).value
        Push-Location $directory
        try {
            foreach ($pair in ($test.properties | Where-Object name -eq ENVIRONMENT).value) {
                $name, $value = $pair -split '=', 2
                $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
                [Environment]::SetEnvironmentVariable($name, $value, 'Process')
            }
            $log = "$($test.name)-focused-test-results.txt"
            & $test.command[0] @arguments -o "$log,txt"
            $result = $LASTEXITCODE
            if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }
            if ($result -ne 0) { throw "$($test.name) 指定用例失败或不存在" }
        } finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
            Pop-Location
        }
    }
}

# 先捕获干净进程环境，避免 VS 开发环境和 Qt 的 DLL 搜索路径泄漏到独立验证。
function New-SideraWorker([string]$ScriptPath, [string[]]$Arguments = @()) {
    if ($ScriptPath.EndsWith('.py')) {
        $start = [Diagnostics.ProcessStartInfo]::new((Get-Command python).Source)
        $options = @('-B', $ScriptPath)
    } else {
        $start = [Diagnostics.ProcessStartInfo]::new((Get-Command pwsh).Source)
        $options = @('-NoProfile','-NonInteractive','-File',$ScriptPath)
    }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.WorkingDirectory = (Resolve-Path "$PSScriptRoot/../..").Path
    foreach ($name in 'GH_TOKEN','GITHUB_TOKEN','GITEE_TOKEN') { [void]$start.Environment.Remove($name) }
    foreach ($arg in $options + $Arguments) {
        $start.ArgumentList.Add($arg)
    }
    return $start
}

# 两路输出异步排空，避免长日志堵住子进程。全部收尾后一起报告失败。
function Invoke-SideraParallel([Collections.IDictionary]$Workers, [scriptblock]$Foreground) {
    $running = @{}
    $failures = @()
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
        foreach ($name in $Workers.Keys) {
            $process = [Diagnostics.Process]::Start($Workers[$name])
            $running[$name] = @{
                Process = $process
                Output = $process.StandardOutput.ReadToEndAsync()
                Error = $process.StandardError.ReadToEndAsync()
            }
        }
        & $Foreground
    } catch {
        $failures += $_.Exception.Message + [Environment]::NewLine + $_.ScriptStackTrace
    } finally {
        Write-Host "Foreground: $($timer.Elapsed)"
        foreach ($name in $running.Keys) {
            $process = $running[$name].Process
            try {
                $process.WaitForExit()
                Write-Host "[$name]"
                Write-Host $running[$name].Output.GetAwaiter().GetResult()
                Write-Host $running[$name].Error.GetAwaiter().GetResult()
                Write-Host "$name exit=$($process.ExitCode) elapsed=$($process.ExitTime - $process.StartTime)"
                if ($process.ExitCode -ne 0) { $failures += "$name 失败，退出码 $($process.ExitCode)" }
            } finally { $process.Dispose() }
        }
    }
    if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
    Write-Host "Parallel total: $($timer.Elapsed)"
}
