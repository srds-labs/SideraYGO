#requires -Version 7.2
# 从已审的 main 提交构建，或继续同一次 Actions。私钥仅由本机 RSA 对象使用。
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateRange(14,2147483647)][int]$BuildNumber,
    [Parameter(Mandatory)][Security.Cryptography.RSA]$SigningKey,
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
    $public = [IO.File]::ReadAllText("$PSScriptRoot/release-public.xml").Trim()
    if ($SigningKey.ToXmlString($false) -cne $public) { throw '发布公钥不匹配' }
    $notes = [IO.File]::ReadAllText("$root/docs/release-notes/$BuildNumber.txt").Replace([string][char]13,'').Trim()
    if ($BuildNumber -ge 15) {
        if ([string]::IsNullOrWhiteSpace($env:GITEE_TOKEN)) { throw '需要为后台上传配置 GITEE_TOKEN' }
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
    Invoke-ReleaseGitHub run watch $RunId -R $repo --exit-status --interval 20 | Out-Host
    $job = Invoke-ReleaseGitHub api "repos/$repo/actions/runs/$RunId" | ConvertFrom-Json
    if ($job.path -cne '.github/workflows/release.yml' -or $job.event -cne 'workflow_dispatch' -or
        $job.head_branch -cne 'main' -or $job.head_sha -cne $commit -or $job.conclusion -cne 'success') {
        throw '工作流或构建提交不匹配'
    }
    $archive = [IO.Path]::GetFullPath($ArchiveRoot)
    $temp = Join-Path $archive ("run-$RunId-" + [guid]::NewGuid().ToString('N'))
    $out = "$temp/output"
    Invoke-ReleaseGitHub run download $RunId -R $repo -n candidate -D $temp
    $policy = @('-R',$repo,'--signer-workflow',"$repo/.github/workflows/release.yml",'--source-ref','refs/heads/main','--source-digest',$commit,'--deny-self-hosted-runners')
    Invoke-ReleaseGitHub attestation verify "$temp/candidate.zip" @policy
    [IO.Compression.ZipFile]::ExtractToDirectory("$temp/candidate.zip",$out)
    foreach ($file in 'SideraYGO-Setup.exe','manifest.bin','inputs.json') {
        Invoke-ReleaseGitHub attestation verify "$out/$file" @policy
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
    $feed = 'sidera-win-x64.json'
    Invoke-WebRequest "https://ygo.xyk.one/sidera/updates/$feed" -OutFile "$temp/live.json" -MaximumRedirection 0
    if ((Get-FileHash "$temp/live.json").Hash -ne $inputs.previousManifestSha256) { throw '线上清单已变化' }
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
} finally {
    $env:PATH = $oldPath
    Pop-Location
}
