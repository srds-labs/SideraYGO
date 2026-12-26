# Windows PowerShell 5.1。一次性签名、虚拟下载和模拟安装，不访问真实安装位置。
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\tools\windows\update-runtime.ps1"
$root = Join-Path ([IO.Path]::GetTempPath()) ('sidera-install-' + [guid]::NewGuid().ToString('N'))
$runtime = "$root\build\sideraygo-portable"
$old = 'a'*32
$nextId = 'b'*32
$program = "$runtime\versions\$old"
$cache = "$runtime\.update-cache"
$signer = [Security.Cryptography.RSACng]::new(2048)
$events = [Collections.Generic.List[string]]::new()
$setup = [Text.Encoding]::UTF8.GetBytes('installer fixture')
function Test-RegisteredInstall($path) { return $path -eq $runtime }
function Read-ReleaseAsset($Relative,$Limit,$Transfer) {
    if ($Relative -eq 'sidera-win-x64.json') { return ,$signed }
    return ,(Read-ReleaseComponent $Relative $Limit $Transfer)
}
function Select-ReleaseRoute { return 'download-hk' }
function New-TransferTimer {
    # 用确定的时间模拟每隔 6.1 秒才到一个 64 KiB 数据块。
    $clock = [pscustomobject]@{time=0L}
    $clock | Add-Member ScriptProperty ElapsedMilliseconds { $this.time+=6100; return $this.time }
    return $clock
}
function Start-ReleaseRange($Http,$Site,$Relative,$Start,$End) {
    $events.Add($Site)
    if (!$slow) { throw 'offline' }
    $message = [Net.Http.HttpRequestMessage]::new()
    $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::PartialContent)
    $count = $End - $Start + 1
    $response.Content = [Net.Http.ByteArrayContent]::new([byte[]]::new($count))
    $response.Content.Headers.ContentLength = $count
    $response.Content.Headers.ContentRange = [Net.Http.Headers.ContentRangeHeaderValue]::new($Start,$End,$End+1)
    return @{message=$message;task=[Threading.Tasks.Task]::FromResult($response)}
}
function Open-InstallerResponse($Http,$Build) {
    $events.Add("setup-$Build")
    $r = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::OK)
    $r.Content = [Net.Http.ByteArrayContent]::new($setup)
    return $r
}
function Start-SilentInstaller($Exe) {
    if ($Exe -ne "$cache\setup-2.exe") { throw 'unexpected file' }
    $events.Add('install')
    [void][IO.Directory]::CreateDirectory("$runtime\versions\$nextId")
    [IO.File]::WriteAllText("$runtime\versions\$nextId\release.json",'{"build":2}')
    [IO.File]::WriteAllText("$runtime\current.txt",$nextId)
}
function Test-ReleaseStartup($path) {
    if ($path -ne "$runtime\versions\$nextId" -or $failSmoke) { throw 'failed smoke' }
    $events.Add('smoke')
}
function Assert-Rejected([scriptblock]$Action) {
    try { & $Action } catch { return }
    throw 'expected rejection'
}
try {
    [void][IO.Directory]::CreateDirectory($program)
    [IO.File]::WriteAllText("$runtime\current.txt",$old)
    $state = @{build=1;publicKey=$signer.ToXmlString($false)}
    [IO.File]::WriteAllText("$program\release.json",($state|ConvertTo-Json -Compress))
    $sha = [Security.Cryptography.SHA256]::Create()
    $hash = [BitConverter]::ToString($sha.ComputeHash($setup)).Replace('-','')
    $files = foreach ($name in 'SideraYGO.exe','SideraEngine.exe','update-runtime.ps1','publish-runtime.ps1','cleanup-runtime.ps1','LICENSE','THIRD_PARTY_NOTICES.md') {
        @{path=$name;size=1;sha256=$hash}
    }
    $release = @{build=2;format='SideraYGO-win-x64-1';gitee='xyk_one/SideraYGO'
        components=@(@{name='client';size=300000;sha256=$hash;files=$files})
        installer=@{size=$setup.Length;sha256=$hash}}
    $data = [Text.Encoding]::UTF8.GetBytes(($release|ConvertTo-Json -Compress -Depth 8))
    $sig = $signer.SignData($data,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $signed = [Text.Encoding]::UTF8.GetBytes((@{manifest=[Convert]::ToBase64String($data);signature=[Convert]::ToBase64String($sig)}|ConvertTo-Json -Compress))
    $notice = Install-ClientRelease $program -CheckOnly
    if ($events.Count -or $notice[-1] -ne 'SIDERA_AVAILABLE=2') { throw 'check triggered download' }
    $result = Install-ClientRelease $program -ExpectedBuild 2
    if (($events -join ',') -ne 'download-hk,download-jp,setup-2' -or $result -ne 'SIDERA_SETUP=2') { throw "wrong fallback: $events $result" }
    if ([IO.File]::ReadAllText("$runtime\current.txt") -ne $old) { throw 'early activation' }
    $events.Clear()
    $slow = $true
    $result = Install-ClientRelease $program -ExpectedBuild 2
    if ($result -ne 'SIDERA_SETUP=2' -or ($events -join ',') -ne 'download-hk,download-jp' -or
        (Get-Item "$cache\$hash.part").Length -ne 131072) { throw "slow failover did not reuse installer or retain progress: $events" }
    $events.Clear()
    Write-Output 'PASS slow primary and backup, preserved partial component and reused verified setup'
    Assert-Rejected { Install-CachedRelease $program 3 }
    [IO.File]::WriteAllText("$cache\setup-2.json",'{}')
    Assert-Rejected { Install-CachedRelease $program 2 }
    [IO.File]::WriteAllBytes("$cache\setup-2.json",$signed)
    $bad = $setup.Clone()
    $bad[0] = $bad[0] -bxor 1
    [IO.File]::WriteAllBytes("$cache\setup-2.exe",$bad)
    Assert-Rejected { Install-CachedRelease $program 2 }
    if ($events.Count) { throw 'ran untrusted installer' }
    [IO.File]::WriteAllBytes("$cache\setup-2.exe",$setup)
    $failSmoke = $true
    Assert-Rejected { Install-CachedRelease $program 2 }
    if ([IO.File]::ReadAllText("$runtime\current.txt") -ne $old -or ($events -join ',') -ne 'install') { throw 'rollback failed' }
    $failSmoke = $false
    Install-CachedRelease $program 2
    if (($events -join ',') -ne 'install,install,smoke' -or [IO.File]::Exists("$cache\setup-2.exe")) { throw 'activation failed' }
    Write-Output 'PASS signed installer fallback, consent, tamper rejection, rollback and activation'
} finally {
    $signer.Dispose()
    if ($sha) { $sha.Dispose() }
    if ([IO.Path]::GetFileName($root) -cmatch '^sidera-install-[a-f0-9]{32}$' -and [IO.Directory]::Exists($root)) {
        [IO.Directory]::Delete($root,$true)
    }
}
