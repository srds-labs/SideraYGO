#requires -Version 7.2
param([string]$Child, [int]$Code)
$ErrorActionPreference = 'Stop'
if ($Child) {
    if ($env:GH_TOKEN -or $env:GITHUB_TOKEN -or $env:GITEE_TOKEN) { throw '子进程不应继承发布凭据' }
    [IO.File]::WriteAllText("$Child.ready",'')
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while (!(Test-Path -LiteralPath (Join-Path ([IO.Path]::GetDirectoryName($Child)) 'go'))) {
        if ($timer.Elapsed.TotalSeconds -gt 10) { throw '工作进程未并行' }
        Start-Sleep -Milliseconds 20
    }
    [Console]::Error.WriteLine('diagnostic-' + $Code)
    [IO.File]::WriteAllText("$Child.done",'')
    exit $Code
}

. "$PSScriptRoot/../tools/windows/focused-tests.ps1"
$build = [IO.Path]::GetFullPath("$PSScriptRoot/../build")
foreach ($scenario in 'pass','candidate','updates','python','regression','all') {
    $dir = Join-Path $build ('pipeline-test-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)
    try {
        $workers = [ordered]@{}
        $expected = @()
        foreach ($branch in 'candidate','updates','python') {
            $code = if ($scenario -ne 'all' -and $scenario -ne $branch) { 0 } else { @{candidate=42;updates=37;python=43}[$branch] }
            # 仅在创建进程参数时设置随机标记，断言命令行和子进程环境不会继承。
            $original = $env:GH_TOKEN
            try {
                $env:GH_TOKEN = [guid]::NewGuid().ToString('N')
                $workers[$branch] = New-SideraWorker $PSCommandPath @('-Child',"$dir/$branch",'-Code',"$code")
                if ($workers[$branch].ArgumentList -contains $env:GH_TOKEN) { throw '凭据进入命令行' }
            } finally { $env:GH_TOKEN = $original }
            if ($code) { $expected += "$branch 失败，退出码 $code" }
        }
        if ($scenario -in 'regression','all') { $expected += 'simulated regression failure' }
        $caught = ''
        try {
            Invoke-SideraParallel $workers {
                $deadline = [Diagnostics.Stopwatch]::StartNew()
                while (!(Test-Path "$dir/updates.ready") -or !(Test-Path "$dir/candidate.ready") -or !(Test-Path "$dir/python.ready")) {
                    if ($deadline.Elapsed.TotalSeconds -gt 10) { throw '未同时启动三个分支' }
                    Start-Sleep -Milliseconds 20
                }
                [IO.File]::WriteAllText("$dir/go",'')
                if ($scenario -in 'regression','all') { throw 'simulated regression failure' }
            }
        } catch { $caught = $_.Exception.Message }
        if ([bool]$caught -ne [bool]$expected.Count) { throw "错误阻断或错误放行 $scenario $caught" }
        foreach ($message in $expected) {
            if (!$caught.Contains($message)) { throw "未报告 $message $caught" }
        }
        if (!(Test-Path "$dir/updates.done") -or !(Test-Path "$dir/candidate.done") -or !(Test-Path "$dir/python.done")) { throw '没有等待全部验证结束' }
        Write-Host "PASS $scenario"
    } finally {
        if ([IO.Path]::GetDirectoryName($dir) -eq $build -and [IO.Path]::GetFileName($dir) -cmatch '^pipeline-test-[a-f0-9]{32}$') {
            Remove-Item -LiteralPath $dir -Recurse -Force
        }
    }
}
