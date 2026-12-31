#requires -Version 7.2
# 从已审的 main 提交构建，或继续同一次 Actions。私钥仅由本机 RSA 对象使用。
[CmdletBinding(DefaultParameterSetName='Publish')]
param(
    [Parameter(Mandatory)][ValidateRange(14,2147483647)][int]$BuildNumber,
    [Parameter(Mandatory,ParameterSetName='Publish')][Security.Cryptography.RSA]$SigningKey,
    [Parameter(Mandatory,ParameterSetName='Prepare')][switch]$PrepareOnly,
    [ValidateRange(1,[long]::MaxValue)][long]$RunId,
    [string]$HotfixTests = '',
    [string]$ArchiveRoot = "$env:LOCALAPPDATA/SRDS/SideraYGO-Releases"
)
$ErrorActionPreference = 'Stop'
$repo = 'srds-labs/SideraYGO'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
function Invoke-ReleaseGitHub {
    $result = & gh @args
    if ($LASTEXITCODE) { throw "GitHub 操作失败 $($args[0])" }
    $result
}
function Get-ReleaseRun {
    $job = Invoke-ReleaseGitHub api "repos/$repo/actions/runs/$RunId" | ConvertFrom-Json
    if ($job.path -cne '.github/workflows/release.yml' -or $job.event -cne 'workflow_dispatch' -or
        $job.head_branch -cne 'main' -or $job.head_sha -cne $commit -or $job.conclusion -cne 'success' -or
        $job.id -ne $RunId -or $job.status -cne 'completed' -or !$job.run_started_at -or $job.run_attempt -lt 1) {
        throw '工作流或构建提交不匹配'
    }
    $job
}
$timer = [Diagnostics.Stopwatch]::StartNew()
$temp = $null
$oldPath = $env:PATH
Push-Location $root
try {
    if (!(Get-Command gh -ErrorAction SilentlyContinue)) {
        $tools = "$env:LOCALAPPDATA/SRDS/SideraYGO-Releases/tools"
        if (!(Test-Path -LiteralPath "$tools/gh.exe")) { throw '需要 GitHub CLI' }
        $env:PATH = "$tools;$oldPath"
    }
    $commit = git rev-parse HEAD
    if ($LASTEXITCODE -or $commit -cnotmatch '^[0-9a-f]{40}$') { throw '无法确定发行提交' }
    $dirty = git status --porcelain --untracked-files=all --ignore-submodules=none
    if ($LASTEXITCODE -or $dirty) { throw '请使用已审提交的干净检出' }
    if (!$PrepareOnly) {
        $public = [IO.File]::ReadAllText("$PSScriptRoot/release-public.xml").Trim()
        if (!$SigningKey -or $SigningKey.ToXmlString($false) -cne $public) { throw '发布公钥不匹配' }
    }
    $notes = [IO.File]::ReadAllText("$root/docs/release-notes/$BuildNumber.txt").Replace([string][char]13,'').Trim()
    if ($BuildNumber -ge 15) {
        if (!$PrepareOnly -and [string]::IsNullOrWhiteSpace($env:GITEE_TOKEN)) { throw '需要为后台上传配置 GITEE_TOKEN' }
        if ([IO.File]::ReadAllText("$root/docs/release-notes/$BuildNumber.gitee.txt").Trim() -cne 'xyk_one/SideraYGO') {
            throw '请核对本次构建的 Gitee 项目路径'
        }
    }
    $HotfixTests = $HotfixTests.Trim()
    if (!$RunId) {
        $main = Invoke-ReleaseGitHub api "repos/$repo/commits/main" --jq .sha
        if ($main -cne $commit) { throw '已审提交与远端 main 不同' }
        $run = Invoke-ReleaseGitHub api --method POST "repos/$repo/actions/workflows/release.yml/dispatches" -H 'X-GitHub-Api-Version: 2026-03-10' -f ref=main -f "inputs[build]=$BuildNumber" -f 'inputs[rehearsal]=false' -f "inputs[hotfix_tests]=$HotfixTests" | ConvertFrom-Json
        $RunId = $run.workflow_run_id
        if (!$RunId) { throw '请核对已启动的工作流编号' }
    }
    Write-Host "构建 https://github.com/$repo/actions/runs/$RunId （重试使用 -RunId $RunId）"
    Invoke-ReleaseGitHub run watch $RunId -R $repo --exit-status --interval 5 | Out-Host
    $job = Get-ReleaseRun
    Write-Host "构建状态已核对，累计 $($timer.Elapsed)"
    $started = ([DateTimeOffset]$job.run_started_at).ToString('o')
    $archive = [IO.Path]::GetFullPath($ArchiveRoot)
    $temp = Join-Path $archive ("run-$RunId-" + [guid]::NewGuid().ToString('N'))
    $out = "$temp/output"
    [IO.Directory]::CreateDirectory($temp) | Out-Null
    & python -B -m tools.sync_release --candidate $temp $RunId $commit $started
    if ($LASTEXITCODE) { throw '无法取得本次正式候选' }
    Write-Host "候选取件已完成，累计 $($timer.Elapsed)"
    $policy = @('-R',$repo,'--signer-workflow',"$repo/.github/workflows/release.yml",'--source-ref','refs/heads/main','--source-digest',$commit,'--deny-self-hosted-runners')
    Invoke-ReleaseGitHub attestation verify "$temp/candidate.zip" @policy
    [IO.Compression.ZipFile]::ExtractToDirectory("$temp/candidate.zip",$out)
    $proofs = 'SideraYGO-Setup.exe','manifest.bin','inputs.json' | ForEach-Object -Parallel {
        $ErrorActionPreference = 'Stop'
        $options = $using:policy
        $file = "$using:out/$_"
        & gh attestation verify $file @options | Out-Host
        if ($LASTEXITCODE -eq 0) { $_ }
    } -ThrottleLimit 3
    if ($proofs.Count -ne 3) { throw '候选文件来源证明未全部通过' }
    if ((Get-ReleaseRun).run_attempt -ne $job.run_attempt) {
        throw '核验期间构建已重跑，请核对候选'
    }
    $inputs = Get-Content -Raw "$out/inputs.json" | ConvertFrom-Json
    $bytes = [IO.File]::ReadAllBytes("$out/manifest.bin")
    $manifest = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    if ($inputs.hotfixTests -isnot [string] -or $inputs.hotfixTests -cne $HotfixTests) {
        throw '本次要求的回归范围与候选构建记录不符，请核对 -HotfixTests 和 RunId'
    }
    if ($inputs.rehearsal -isnot [bool] -or $inputs.rehearsal -or $inputs.sourceCommit -cne $commit -or
        $inputs.build -ne $BuildNumber -or $inputs.runId -ne "$RunId" -or
        $inputs.sourceSha256 -ne (Get-FileHash "$out/source-$BuildNumber.zip").Hash -or
        $inputs.installerSha256 -ne (Get-FileHash "$out/SideraYGO-Setup.exe").Hash -or
        $manifest.installer.sha256 -ne $inputs.installerSha256 -or
        $manifest.installer.size -ne (Get-Item "$out/SideraYGO-Setup.exe").Length -or
        $inputs.manifestPayloadSha256 -ne [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -or
        $manifest.format -cne 'SideraYGO-win-x64-1' -or $manifest.build -ne $BuildNumber -or $manifest.notes -cne $notes) {
        throw '拒绝签署演练包、版本或内容不匹配的候选'
    }
    if ($manifest.components.Count -ne 4 -or ($BuildNumber -ge 15 -and $manifest.gitee -cne 'xyk_one/SideraYGO')) {
        throw '候选组件或下载入口不符'
    }
    foreach ($name in 'client','engine','runtime','updater') {
        $component = @($manifest.components | Where-Object name -CEQ $name)
        $path = "$out/assets/win-$BuildNumber/$name.zip"
        if ($component.Count -ne 1 -or (Get-Item -LiteralPath $path).Length -ne $component[0].size -or
            (Get-FileHash -LiteralPath $path).Hash -ne $component[0].sha256) {
            throw "候选组件校验失败：$name"
        }
    }
    $feed = 'sidera-win-x64.json'
    Invoke-WebRequest "https://ygo.xyk.one/sidera/updates/$feed" -OutFile "$temp/live.json" -MaximumRedirection 0
    if ((Get-FileHash "$temp/live.json").Hash -ne $inputs.previousManifestSha256) { throw '线上清单已变化' }
    if ($PrepareOnly) {
        Write-Host "正式候选已核验，未签名或发布。RunId $RunId，准备耗时 $($timer.Elapsed)"
        return
    }
    Write-Host "来源证明、候选内容和上版清单已核对，累计 $($timer.Elapsed)"
    $signature = $SigningKey.SignData($bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $envelope = [ordered]@{manifest=[Convert]::ToBase64String($bytes); signature=[Convert]::ToBase64String($signature)}
    [IO.File]::WriteAllText("$out/assets/$feed",($envelope | ConvertTo-Json -Compress))
    & "$PSScriptRoot/stage-website-installer.ps1" -ReleaseDirectory $out
    $target = "$archive/win-$BuildNumber"
    if (Test-Path -LiteralPath $target) {
        foreach ($path in 'inputs.json','SideraYGO-Setup.exe',"assets/$feed") {
            if ((Get-FileHash "$target/$path").Hash -ne (Get-FileHash "$out/$path").Hash) { throw '已有其他构建占用归档目录' }
        }
    } else {
        [IO.Directory]::Move($out,$target)
        $out = $target
    }
    & python -B -m tools.sync_release $out $BuildNumber $commit
    if ($LASTEXITCODE) { throw '未完成同步，请核对网站、GitHub、Gitee 和备份后继续同一 RunId' }
    Write-Host "已切换并核对更新清单，发布脚本累计 $($timer.Elapsed)"
} finally {
    $env:PATH = $oldPath
    Pop-Location
    if ($PrepareOnly -and $temp -and (Test-Path -LiteralPath $temp)) {
        [IO.Directory]::Delete($temp,$true)
    }
}
