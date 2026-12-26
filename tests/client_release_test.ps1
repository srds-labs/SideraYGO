# 在临时副本中使用一次性签名和本地资产。发布器使用 pwsh，后台助手使用系统 Windows PowerShell。
param([string]$Fixture)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
if (-not $Fixture) {
    foreach ($suite in 'download_routes_test.ps1','installer_fallback_test.ps1') {
        & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -File "$PSScriptRoot\$suite"
        if ($LASTEXITCODE) { throw "更新验证失败：$suite" }
    }
    $install = Join-Path $repo 'build/sideraygo-portable'
    $version = [IO.File]::ReadAllText("$install\current.txt").Trim()
    if ($version -cnotmatch '^[a-f0-9]{32}$') { throw '请先生成运行包' }
    $build = Join-Path $repo 'build'
    $fixture = Join-Path $build ('release-test-' + [guid]::NewGuid().ToString('N'))
    $signer = [Security.Cryptography.RSA]::Create(2048)
    try {
        $notesPath = Join-Path $build ('notes-' + [guid]::NewGuid().ToString('N') + '.txt')
        [IO.File]::WriteAllText($notesPath,"【对局】`n• 点卡即可选择。")
        & "$repo\tools\windows\prepare-release.ps1" -NotesPath $notesPath -PackageDirectory "$install\versions\$version" -OutputDirectory $fixture -BuildNumber 2 -SigningKey $signer
        $assets = "$fixture\assets"
        $published = Get-ChildItem -LiteralPath $assets -File -Recurse -Force | ForEach-Object {
            [IO.Path]::GetRelativePath($assets,$_.FullName).Replace('\','/')
        }
        if ((($published | Sort-Object) -join ',') -cne 'sidera-win-x64.json,win-2/client.zip,win-2/engine.zip,win-2/runtime.zip,win-2/updater.zip') {
            throw "更新目录只能包含清单和四个组件：$published"
        }
        [IO.Compression.ZipFile]::ExtractToDirectory("$fixture\SideraYGO-win-x64-2.zip","$fixture\unpacked")
        if (-not [IO.File]::Exists("$fixture\unpacked\SideraYGO.exe")) { throw '首装包缺少启动器' }
        Write-Output 'PASS: portable ZIP isolated from published assets'
        & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -File $PSCommandPath -Fixture $fixture
        if ($LASTEXITCODE) { throw '发行包本地更新验证失败' }
    } finally {
        $signer.Dispose()
        if ($notesPath) { [IO.File]::Delete($notesPath) }
        if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($fixture)) -eq $build -and [IO.Path]::GetFileName($fixture) -cmatch '^release-test-[0-9a-f]{32}$' -and [IO.Directory]::Exists($fixture)) {
            Remove-Item -LiteralPath $fixture -Recurse -Force
        }
    }
    return
}
if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($fixture)) -ne "$repo\build" -or
    [IO.Path]::GetFileName($fixture) -cnotmatch '^release-test-[0-9a-f]{32}$') { throw '需要隔离测试目录' }
$install = "$fixture\unpacked\build\sideraygo-portable"
function Get-TestVersion { [IO.File]::ReadAllText("$install\current.txt").Trim() }
$old = Get-TestVersion
$program = "$install\versions\$old"
. "$program\update-runtime.ps1"
$requests = [Collections.Generic.List[string]]::new()
$reports = [Collections.Generic.List[string]]::new()
$realReport = ${function:Send-ReleaseProgress}
function Send-ReleaseProgress([int]$Step,[long]$Received=0,[long]$Total=0) {
    $reports.Add("$Step,$Received,$Total")
    & $realReport $Step $Received $Total
}
function Read-ReleaseAsset([string]$Relative,[long]$Limit) {
    $requests.Add($Relative)
    if ($fault -eq 'empty') { return }
    if ($fault -eq 'offline') { throw 'simulated network failure' }
    $bytes = [IO.File]::ReadAllBytes("$fixture\assets\$Relative")
    if ($bytes.Length -gt $Limit) { throw '超出读取限制' }
    if ($fault -eq 'signature' -and $Relative -like '*.json') {
        $wrapper = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        $sig = [Convert]::FromBase64String($wrapper.signature)
        $sig[0] = $sig[0] -bxor 1
        $wrapper.signature = [Convert]::ToBase64String($sig)
        $bytes = [Text.Encoding]::UTF8.GetBytes(($wrapper | ConvertTo-Json -Compress))
    }
    if ($fault -eq 'archive' -and $Relative -like '*.zip') { $bytes[0] = $bytes[0] -bxor 1 }
    return ,$bytes
}
$state = [IO.File]::ReadAllText("$program\release.json") | ConvertFrom-Json
if ($state.build -ne 2 -or $state.publicKey -match '<D>') { throw '首装包版本或公钥无效' }
$fault = 'empty'
Install-ClientRelease $program
if ((Get-TestVersion) -ne $old -or ($requests -join ',') -cne 'sidera-win-x64.json') { throw '首发尚无更新时错误切换版本' }
Write-Output 'PASS: no update published yet'
$fault = ''
$requests.Clear()
$notes = [IO.File]::ReadAllText("$program\release-notes.txt")
if ($notes -cne "【对局】`n• 点卡即可选择。" -or
    -not [IO.File]::ReadAllText("$fixture\SideraYGO-Build-2.txt").Replace("`r","").EndsWith($notes)) {
    throw '安装包与群公告中的更新日志不一致'
}
$state.build = 3
[IO.File]::WriteAllText("$program\release.json",($state | ConvertTo-Json -Compress))
Install-ClientRelease $program
if ((Get-TestVersion) -ne $old -or ($requests -join ',') -cne 'sidera-win-x64.json') { throw '回退的清单触发降级' }
Write-Output 'PASS: older manifest cannot downgrade the installed build'
$state.build = 1
[IO.File]::WriteAllText("$program\release.json",($state | ConvertTo-Json -Compress))
foreach ($options in @(@{CheckOnly=$true},@{ExpectedBuild=3})) {
    $requests.Clear()
    $notice = Install-ClientRelease $program @options
    if ($notice.Count -ne 2 -or $notice[0] -cne ('SIDERA_NOTES=' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($notes))) -or
        $notice[1] -cne 'SIDERA_AVAILABLE=2' -or ($requests -join ',') -cne 'sidera-win-x64.json' -or
        (Get-TestVersion) -ne $old -or (Get-ChildItem -LiteralPath $install -Filter '.package-*')) {
        throw '检查更新或确认目标变更时不应下载组件或安装'
    }
}
if ($reports.Count) { throw '只检查更新时不应报告安装进度' }
Write-Output 'PASS: signed check and changed target require consent before downloads'
$expected = (Get-FileHash -LiteralPath "$program\SideraYGO.exe").Hash
[IO.File]::WriteAllText("$program\SideraYGO.exe",'old fixture')
$realProbe = ${function:Test-ReleaseStartup}
function Test-ReleaseStartup([string]$Directory) {
    if ($fault -eq 'startup') { throw 'simulated startup failure' }
    & $realProbe $Directory
}
foreach ($fault in @('offline','signature','archive','startup')) {
    $requests.Clear()
    $rejected = $false
    try { Install-ClientRelease $program } catch {
        if ($fault -eq 'startup' -and $_.Exception.Message -ne 'simulated startup failure') { throw }
        $rejected = $true
    }
    if (-not $rejected -or (Get-TestVersion) -ne $old -or (Get-ChildItem -LiteralPath $install -Filter '.package-*')) { throw "未安全拒绝 $fault" }
    if ($fault -eq 'signature' -and $requests.Count -ne 1) { throw '验签失败后继续下载' }
    if ($fault -eq 'archive' -and $requests -notcontains 'win-2/client.zip') { throw '未验证损坏的程序包' }
    Write-Output "PASS: rejected $fault"
}
$fault = ''
$requests.Clear()
$reports.Clear()
$result = @(Install-ClientRelease $program -ExpectedBuild 2)
$size = (Get-Item "$fixture\assets\win-2\client.zip").Length
if (($reports -join '|') -cne "0,0,$size|0,$size,$size|1,0,0|2,0,0|3,0,0") {
    throw '程序更新的下载量或四阶段顺序错误'
}
Write-Output 'PASS: exact download total excludes reused files and precedes verification, smoke and apply'
if ($result[-1] -cne 'SIDERA_READY=2') { throw '确认安装后未通知客户端重启' }
$new = Get-TestVersion
if (([IO.File]::ReadAllText("$install\versions\$new\release.json") | ConvertFrom-Json).engineUpdate) {
    throw '主程序更新不能标记为单独引擎更新'
}
if ($new -eq $old -or [IO.File]::ReadAllText("$install\.previous-$new").Trim() -ne $old -or
    [IO.File]::ReadAllText("$program\SideraYGO.exe") -ne 'old fixture' -or
    (Get-FileHash -LiteralPath "$install\versions\$new\SideraYGO.exe").Hash -ne $expected -or
    [IO.File]::ReadAllText("$install\versions\$new\deployment-smoke.log") -notmatch 'Home first frame: PASS' -or
    ($requests -join ',') -ne 'sidera-win-x64.json,win-2/client.zip') { throw '未正确复用本地程序组件或切换版本' }
Write-Output 'PASS: only client.zip downloaded, isolated home smoke passed, old version retained'
$requests.Clear()
Install-ClientRelease "$install\versions\$new"
Install-ClientRelease $program
if ($requests.Count -ne 1 -or (Get-TestVersion) -ne $new) { throw '已是最新或已退出使用的包重复下载' }
Write-Output 'PASS: current version skips downloads and old version cannot overwrite it'

# 模拟上个构建与当前构建只有决斗引擎不同。复用临时安装，不读取真实用户资源。
$program = "$install\versions\$new"
$engineHash = (Get-FileHash -LiteralPath "$program\SideraEngine.exe").Hash
$clientHash = (Get-FileHash -LiteralPath "$program\SideraYGO.exe").Hash
[IO.File]::WriteAllText("$program\release.json",($state | ConvertTo-Json -Compress))
[IO.File]::WriteAllText("$program\SideraEngine.exe",'old engine')
$requests.Clear()
Install-ClientRelease $program
$engineVersion = Get-TestVersion
$updated = "$install\versions\$engineVersion"
$activation = ([IO.File]::ReadAllText("$updated\release.json") | ConvertFrom-Json).engineUpdate
if ($activation.from -cne $new -or $activation.sha256 -ne $engineHash) { throw '引擎切换缺少来源版本或校验信息' }
if ($engineVersion -eq $new -or [IO.File]::ReadAllText("$install\.previous-$engineVersion").Trim() -ne $new -or
    [IO.File]::ReadAllText("$program\SideraEngine.exe") -ne 'old engine' -or
    (Get-FileHash -LiteralPath "$updated\SideraEngine.exe").Hash -ne $engineHash -or
    (Get-FileHash -LiteralPath "$updated\SideraYGO.exe").Hash -ne $clientHash -or
    ($requests -join ',') -cne 'sidera-win-x64.json,win-2/engine.zip') { throw '引擎单独更新或版本切换失败' }
Write-Output 'PASS: only engine.zip downloaded, client unchanged, old engine retained'

# 用同一份发行材料里的另一份安装，验证只有维护脚本变更时无需下载运行库。
$install = "$fixture\portable\build\sideraygo-portable"
$program = "$install\versions\$(Get-TestVersion)"
[IO.File]::AppendAllText("$program\update-runtime.ps1", "`n# previous build")
$state | Add-Member -NotePropertyName engineUpdate -NotePropertyValue @{ from=$new; sha256=$engineHash }
[IO.File]::WriteAllText("$program\release.json",($state | ConvertTo-Json -Compress))
$requests.Clear()
Install-ClientRelease $program
$updated = "$install\versions\$(Get-TestVersion)"
$installed = [IO.File]::ReadAllText("$updated\release.json") | ConvertFrom-Json
if ($installed.engineUpdate -or $installed.build -ne 2 -or $installed.publicKey -cne $state.publicKey -or
    ($requests -join ',') -cne 'sidera-win-x64.json,win-2/updater.zip') { throw '维护脚本变更未按组件更新或发布公钥发生变化' }
Write-Output 'PASS: only updater.zip downloaded, signing key preserved'

# 同次更新跨组件时，第二个包接着前一个包的字节数继续计数。
$program = $updated
[IO.File]::WriteAllText("$program\release.json",($state | ConvertTo-Json -Compress))
[IO.File]::WriteAllText("$program\SideraYGO.exe",'old client')
[IO.File]::WriteAllText("$program\SideraEngine.exe",'old engine')
$requests.Clear()
$reports.Clear()
Install-ClientRelease $program -ExpectedBuild 2
$first = (Get-Item "$fixture\assets\$($requests[1])").Length
$total = $size + (Get-Item "$fixture\assets\win-2\engine.zip").Length
if ($requests.Count -ne 3 -or ($reports -join '|') -cne "0,0,$total|0,$first,$total|0,$total,$total|1,0,0|2,0,0|3,0,0") {
    throw '下载多个组件时进度未连续累计'
}
Write-Output 'PASS: download byte counts accumulate across multiple components'
