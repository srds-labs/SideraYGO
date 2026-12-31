#requires -Version 7.2
# 临时目录内的命令替身。无发行私钥，不访问网络。
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ("sidera-retry-" + [guid]::NewGuid().ToString('N'))
$originalPath = $env:PATH
$originalToken = $env:GITEE_TOKEN
$originalTestRoot = $env:TEST_ROOT
$originalCommit = $env:TEST_COMMIT
$originalFailure = $env:TEST_FAIL
$testKey = [Security.Cryptography.RSA]::Create(2048)
try {
    $env:PATH = $root
    $env:TEST_ROOT = $root
    $env:TEST_COMMIT = 'a' * 40
    $entry = "$root/tools/windows/publish-release.ps1"
    $archive = "$root/archive"
    $fixture = "$root/fixture"
    foreach ($path in 'tools/windows','docs/release-notes','fixture/assets/win-15','proofs') {
        [IO.Directory]::CreateDirectory("$root/$path") | Out-Null
    }
    Copy-Item "$PSScriptRoot/../tools/windows/publish-release.ps1" $entry
    [IO.File]::WriteAllText("$root/docs/release-notes/15.txt",'• test')
    [IO.File]::WriteAllText("$root/docs/release-notes/15.gitee.txt",'xyk_one/SideraYGO')
    function git {
        $global:LASTEXITCODE = 0
        if ($args[0] -eq 'rev-parse') { $env:TEST_COMMIT }
        elseif ($args[0] -ne 'status') { throw 'unexpected git' }
    }
    function python {
        if ($args[3] -eq "$archive/win-15" -and $args[4] -eq 15 -and $args[5] -ceq $env:TEST_COMMIT) {
            if (!(Test-Path "$archive/win-15/test-signature-verified")) { throw 'stage check required' }
            $global:LASTEXITCODE = 0
            [IO.File]::WriteAllText("$root/simulated-sync",'ok')
            return
        }
        if ($args[3] -cne '--candidate' -or $args[5] -ne 123 -or $args[6] -cne $env:TEST_COMMIT) {
            throw 'unexpected sync'
        }
        [IO.Compression.ZipFile]::CreateFromDirectory($fixture,"$($args[4])/candidate.zip")
        $global:LASTEXITCODE = 0
    }
    function Invoke-WebRequest($Uri,$OutFile,$MaximumRedirection) {
        if ($MaximumRedirection -ne 0) { throw 'redirect' }
        [IO.File]::WriteAllText($OutFile,$baseline)
    }
    @'
if ($args[0] -eq 'attestation') {
    $name = [IO.Path]::GetFileName($args[2])
    $policy = '-R srds-labs/SideraYGO --signer-workflow srds-labs/SideraYGO/.github/workflows/release.yml ' +
              "--source-ref refs/heads/main --source-digest $env:TEST_COMMIT --deny-self-hosted-runners"
    if (($args[3..($args.Count - 1)] -join ' ') -cne $policy -or !(Test-Path $args[2])) { exit 1 }
    [IO.File]::WriteAllText("$env:TEST_ROOT/proofs/$name",'checked')
    if ($name -eq $env:TEST_FAIL) { exit 1 }
} elseif ($args[0] -eq 'run' -and $args[1] -eq 'watch') {
    if ($args[2] -ne 123 -or $args -notcontains '--exit-status') { exit 1 }
} elseif ($args[0] -eq 'api' -and $args[1] -like '*/commits/main') {
    $env:TEST_COMMIT
} elseif ($args[0] -eq 'api' -and $args[2] -eq 'POST') {
    if ($args -notcontains 'inputs[rehearsal]=false' -or $args -notcontains 'inputs[hotfix_tests]=network') { exit 1 }
    '{"workflow_run_id":123}'
} elseif ($args[0] -eq 'api' -and $args[1] -like '*/actions/runs/123') {
    $attempt = if ($env:TEST_FAIL -eq 'rerun' -and (Test-Path "$env:TEST_ROOT/proofs/inputs.json")) { 2 } else { 1 }
    @{ path='.github/workflows/release.yml';event='workflow_dispatch';head_branch='main';head_sha=$env:TEST_COMMIT
       status='completed';id=123;conclusion='success';run_attempt=$attempt;run_started_at='2026-12-30T00:00:00Z' } | ConvertTo-Json
} else { exit 1 }
exit 0
'@ | Set-Content "$root/gh.ps1"
    if ((Get-Command gh).Source -ne (Resolve-Path "$root/gh.ps1").Path) { throw 'expected gh stub' }
    $baseline = 'previous'
    [IO.File]::WriteAllText("$root/live",$baseline)
    $parts = foreach ($name in 'client','runtime','engine','updater') {
        $part = "$fixture/assets/win-15/$name.zip"
        [IO.File]::WriteAllText($part,$name)
        @{ name=$name;size=$name.Length;sha256=(Get-FileHash $part).Hash }
    }
    [IO.File]::WriteAllText("$fixture/source-15.zip",'source')
    [IO.File]::WriteAllText("$fixture/SideraYGO-Setup.exe",'setup')
    $sha = (Get-FileHash "$fixture/SideraYGO-Setup.exe").Hash
    $manifest = @{format='SideraYGO-win-x64-1';build=15;notes='• test';installer=@{size=5;sha256=$sha}
                  components=$parts;gitee='xyk_one/SideraYGO'}
    [IO.File]::WriteAllText("$fixture/manifest.bin",($manifest | ConvertTo-Json -Depth 5))
    $inputs = @{build=15;runId='123';hotfixTests='network';rehearsal=$false;sourceCommit=$env:TEST_COMMIT
                installerSha256=$sha;sourceSha256=(Get-FileHash "$fixture/source-15.zip").Hash
                manifestPayloadSha256=(Get-FileHash "$fixture/manifest.bin").Hash
                previousManifestSha256=(Get-FileHash "$root/live").Hash}
    function Confirm-Preparation([string]$failure='', [string]$scope='network', [switch]$Dispatch) {
        Get-ChildItem "$root/proofs" -File | Remove-Item
        [IO.File]::WriteAllText("$fixture/inputs.json",($inputs | ConvertTo-Json))
        $options = @{}
        if (!$Dispatch) { $options.RunId = 123 }
        try {
            & $entry -BuildNumber 15 -PrepareOnly -ArchiveRoot $archive -HotfixTests $scope @options
            if ($failure) { throw "expected rejection" }
        } catch {
            if (!$failure -or !$_.Exception.Message.Contains($failure)) { throw }
        }
        if ((Get-ChildItem $archive).Count -ne 0) { throw 'unexpected archive or leftover' }
        if ((Get-ChildItem "$root/proofs").Count -ne 4) { throw 'missing proof' }
    }
    $env:TEST_FAIL = ''
    Confirm-Preparation -Dispatch
    Confirm-Preparation
    Confirm-Preparation '回归范围' -scope 'ui'
    $baseline = 'newer'
    Confirm-Preparation '线上清单'
    $baseline = 'previous'
    $inputs.rehearsal = $true
    Confirm-Preparation '演练包'
    $inputs.rehearsal = $false
    $env:TEST_FAIL = 'inputs.json'
    Confirm-Preparation '来源证明'
    $env:TEST_FAIL = 'rerun'
    Confirm-Preparation '构建已重跑'
    $env:TEST_FAIL = ''
    [IO.File]::WriteAllText("$fixture/assets/win-15/client.zip",'wrong')
    Confirm-Preparation '组件校验'
    # 正向续发仍走相同脚本，临时密钥只签合成数据，替身不执行上传。
    [IO.File]::WriteAllText("$fixture/assets/win-15/client.zip",'client')
    [IO.File]::WriteAllText("$root/tools/windows/release-public.xml",$testKey.ToXmlString($false))
    @'
param($ReleaseDirectory)
$record = Get-Content -Raw "$ReleaseDirectory/assets/sidera-win-x64.json" | ConvertFrom-Json
if (!$testKey.VerifyData([IO.File]::ReadAllBytes("$ReleaseDirectory/manifest.bin"),
        [Convert]::FromBase64String($record.signature),[Security.Cryptography.HashAlgorithmName]::SHA256,
        [Security.Cryptography.RSASignaturePadding]::Pkcs1)) { throw 'wrong signature' }
[IO.File]::WriteAllText("$ReleaseDirectory/test-signature-verified",'ok')
'@ | Set-Content "$root/tools/windows/stage-website-installer.ps1"
    $env:GITEE_TOKEN = 'test-only'
    Get-ChildItem "$root/proofs" -File | Remove-Item
    & $entry -BuildNumber 15 -RunId 123 -ArchiveRoot $archive -SigningKey $testKey -HotfixTests network
    if (!(Test-Path "$root/simulated-sync") -or (Get-ChildItem "$root/proofs").Count -ne 4) {
        throw 'missing verification on publish'
    }
} finally {
    $env:GITEE_TOKEN = $originalToken
    $env:TEST_ROOT = $originalTestRoot
    $env:TEST_COMMIT = $originalCommit
    $env:TEST_FAIL = $originalFailure
    $testKey.Dispose()
    $env:PATH = $originalPath
    if (Test-Path -LiteralPath $root) { [IO.Directory]::Delete($root,$true) }
}
