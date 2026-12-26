#requires -Version 5.1
# Windows 内置 PowerShell 后台运行。只处理程序版本目录，绝不访问游戏资源目录。
param([switch]$CheckOnly, [int]$ExpectedBuild, [string]$PauseFile, [int]$WaitForClient)

function Test-ReleasePaused {
    if ($PauseFile -and [IO.File]::Exists($PauseFile)) {
        throw [OperationCanceledException]::new('下载已暂停')
    }
}
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression

# 直接写进程输出，不能混到 PowerShell 管道返回的压缩包或变更文件列表中。
function Send-ReleaseProgress([int]$Step,[long]$Received=0,[long]$Total=0) {
    [Console]::Out.WriteLine("SIDERA_PROGRESS=$Step,$Received,$Total")
    [Console]::Out.Flush()
}

# 探测只在确认更新后进行。每次更新共享一次选择，失败时保留已收字节。
Add-Type -AssemblyName System.Net.Http
function New-ReleaseHttp([int]$Timeout) {
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseCookies = $false
    $http = [Net.Http.HttpClient]::new($handler)
    $http.DefaultRequestHeaders.UserAgent.ParseAdd('SideraYGO-Windows')
    $http.Timeout = [TimeSpan]::FromMilliseconds($Timeout)
    $http.MaxResponseContentBufferSize = 128KB
    return $http
}

function Start-ReleaseRange($Http,[string]$Site,[string]$Relative,[long]$Start,[long]$End,[switch]$Probe) {
    $uri = [uri]("https://$Site.xyk.one/sidera/updates/$Relative")
    $message = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $uri)
    $message.Headers.Range = [Net.Http.Headers.RangeHeaderValue]::new($Start, $End)
    $mode = if ($Probe) { 'ResponseContentRead' } else { 'ResponseHeadersRead' }
    try {
        return @{ message=$message; task=$Http.SendAsync($message,[Net.Http.HttpCompletionOption]$mode) }
    } catch { $message.Dispose(); throw }
}

function Assert-ReleaseRange($Response,[long]$Start,[long]$End,[long]$Size) {
    $range = $Response.Content.Headers.ContentRange
    if ([int]$Response.StatusCode -ne 206 -or !$range -or $range.Unit -ne 'bytes' -or
        $range.From -ne $Start -or $range.To -ne $End -or $range.Length -ne $Size -or
        $Response.Content.Headers.ContentLength -ne ($End - $Start + 1)) {
        throw '更新包版本或范围不符'
    }
}

function Select-ReleaseRoute($Sites,[string]$Relative,[long]$Size,[int]$Timeout=4500) {
    $http = New-ReleaseHttp $Timeout
    $length = [Math]::Min([long]128KB,$Size)
    $pending = @{}
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
        foreach ($site in $Sites) {
            try { $pending[$site] = Start-ReleaseRange $http $site $Relative 0 ($length - 1) -Probe }
            catch { continue }
        }
        while ($pending.Count -and $timer.ElapsedMilliseconds -lt $Timeout) {
            $names = @($pending.Keys)
            $tasks = [Threading.Tasks.Task[]]@($names | ForEach-Object { $pending[$_].task })
            $index = [Threading.Tasks.Task]::WaitAny($tasks,[int][Math]::Max(1L,$Timeout - $timer.ElapsedMilliseconds))
            if ($index -lt 0) { break }
            $site = $names[$index]
            $item = $pending[$site]
            $pending.Remove($site)
            try {
                $response = $item.task.GetAwaiter().GetResult()
                try {
                    Assert-ReleaseRange $response 0 ($length - 1) $Size
                    if ($response.Content.ReadAsByteArrayAsync().Result.Length -eq $length) { return $site }
                } finally { $response.Dispose() }
            } catch { continue } finally { $item.message.Dispose() }
        }
    } finally {
        $http.Dispose()
        foreach ($item in $pending.Values) {
            $item.message.Dispose()
            if ($item.task.Status -eq 'RanToCompletion') { $item.task.Result.Dispose() }
        }
    }
}

# 仅复用与本次签名清单中压缩包摘要一致的缓存。完整包仍由调用方验签、验大小和 SHA-256。
function Read-ReleaseComponent([string]$Relative,[long]$Size,$Transfer) {
    $partial = $null
    try {
        if ($Transfer.partial) {
            Assert-ReleasePath $Transfer.partial
            $partial = [IO.File]::Open($Transfer.partial,'OpenOrCreate','ReadWrite','None')
            if ($partial.Length -gt $Size) { $partial.SetLength(0) }
        }
        return ,(Receive-ReleaseBytes $Relative $Size $Transfer $partial)
    } finally { if ($partial) { $partial.Dispose() } }
}

function New-TransferTimer { return [Diagnostics.Stopwatch]::StartNew() }

function Receive-ReleaseBytes([string]$Relative,[long]$Size,$Transfer,$Partial) {
    Test-ReleasePaused
    $bytes = [byte[]]::new($Size)
    $cursor = 0L
    if ($Partial -and $Partial.Length) {
        while ($cursor -lt $Partial.Length) {
            $n = $Partial.Read($bytes,[int]$cursor,[int]($Partial.Length - $cursor))
            if (!$n) { throw '无法读取已保存的进度' }
            $cursor += $n
        }
        Send-ReleaseProgress 0 ($Transfer.done + $cursor) $Transfer.total
        if ($cursor -eq $Size) { return ,$bytes }
    }
    $sites = @('download-hk','download-jp')
    if (!$Transfer.route) {
        $Transfer.route = Select-ReleaseRoute $sites $Relative $Size
        if (!$Transfer.route) { $Transfer.route = 'download-jp' }
    }
    $timer = New-TransferTimer
    $lastReport = 0L
    $retested = $false
    $http = New-ReleaseHttp 10000
    try {
        # 专用线路都不可用时，原站仍可按版本路径续传。
        for ($attempt=0; $attempt -lt 3; $attempt++) {
            Test-ReleasePaused
            $site = if ($attempt -eq 2) { 'ygo' } else { $Transfer.route }
            $other = if ($site -eq $sites[0]) { $sites[1] } else { $sites[0] }
            $item = $response = $null
            try {
                $item = Start-ReleaseRange $http $site $Relative $cursor ($Size - 1)
                $response = $item.task.GetAwaiter().GetResult()
                Assert-ReleaseRange $response $cursor ($Size - 1) $Size
                $stream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                $buffer = [byte[]]::new(65536)
                $since = $timer.ElapsedMilliseconds
                $base = $cursor
                while ($cursor -lt $Size) {
                    $read = $stream.ReadAsync($buffer,0,[int][Math]::Min(65536L,$Size - $cursor))
                    if (!$read.Wait(10000) -or !$read.Result) { throw '程序包传输中断' }
                    [Array]::Copy($buffer,0L,$bytes,$cursor,[long]$read.Result)
                    if ($Partial) {
                        try { $Partial.Write($buffer,0,$read.Result) }
                        catch { $Transfer.writeFailed = $true; throw }
                    }
                    $cursor += $read.Result
                    $now = $timer.ElapsedMilliseconds
                    Test-ReleasePaused
                    if ($now - $lastReport -ge 80) {
                        Send-ReleaseProgress 0 ($Transfer.done + $cursor) $Transfer.total
                        $lastReport = $now
                    }
                    if (($attempt -eq 0 -or ($attempt -eq 1 -and $Transfer.installer)) -and !$retested -and $now - $since -ge 6000 -and $Size - $cursor -gt 128KB) {
                        $speed = ($cursor - $base) * 1000 / ($now - $since)
                        $since = $now
                        $base = $cursor
                        if ($speed -lt 96KB) {
                            # 有签名完整包时，分别实测两条线路。慢速也保留当前断点。
                            if ($Transfer.installer) { throw [Net.WebException]::new('组件下载过慢') }
                            $retested = $true
                            # 备线需在原速度的 1.5 倍所需时间内完成样本。
                            $budget = [int][Math]::Min(4500.0,128KB * 1000 / (1.5 * $speed))
                            if ((Select-ReleaseRoute @($other) $Relative $Size $budget) -eq $other) {
                                $Transfer.route = $other
                                break
                            }
                        }
                    }
                }
                if ($cursor -eq $Size) { return ,$bytes }
            } catch {
                Test-ReleasePaused
                if ($Transfer.writeFailed) { throw }
                if ($Transfer.installer -and $attempt -eq 1) {
                    $Transfer.useInstaller = $true
                    throw
                }
                if ($attempt -eq 2) { throw }
                $Transfer.route = $other
            } finally {
                if ($response) { $response.Dispose() }
                if ($item) { $item.message.Dispose() }
            }
        }
    } finally { $http.Dispose() }
}

function Read-ReleaseAsset([string]$Relative,[long]$Limit,$Transfer) {
    if ($Relative -cne 'sidera-win-x64.json') {
        if ($Relative -cnotmatch '\Awin-[1-9][0-9]*/(client|engine|runtime|updater)\.zip\z' -or
            $Limit -lt 1 -or $Limit -gt 256MB) { throw '不支持的程序更新文件' }
        return ,(Read-ReleaseComponent $Relative $Limit $Transfer)
    }
    # 清单始终从原站读取，网络失败时改直连日本。验签仍由调用方完成。
    $http = New-ReleaseHttp 7000
    try {
        $http.MaxResponseContentBufferSize = $Limit
        foreach ($site in 'ygo','download-jp') {
            try {
                $response = $http.GetAsync("https://$site.xyk.one/sidera/updates/$Relative").GetAwaiter().GetResult()
                try {
                    if ([int]$response.StatusCode -eq 204) { return }
                    if ([int]$response.StatusCode -ne 200) { throw '更新响应异常' }
                    return ,$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
                } finally { $response.Dispose() }
            } catch { if ($site -eq 'download-jp') { throw } }
        }
    } finally { $http.Dispose() }
}

function Test-ReleaseStartup([string]$Program) {
    $probe = [Diagnostics.ProcessStartInfo]::new()
    $probe.FileName = "$Program\SideraYGO.exe"
    $probe.WorkingDirectory = $Program
    $probe.UseShellExecute = $false
    $probe.CreateNoWindow = $true
    $probe.WindowStyle = 'Hidden'
    $probe.RedirectStandardError = $true
    $probe.Arguments = '--home-smoke-test --data-root "' + $Program + '"'
    $probe.EnvironmentVariables['QT_QPA_PLATFORM'] = 'offscreen'
    $probe.EnvironmentVariables['QT_QUICK_BACKEND'] = 'software'
    $probe.EnvironmentVariables['QT_QPA_FONTDIR'] = "$env:SystemRoot\Fonts"
    $probe.EnvironmentVariables['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot"
    foreach ($name in @('QT_PLUGIN_PATH','QT_QPA_PLATFORM_PLUGIN_PATH','QML_IMPORT_PATH','QML2_IMPORT_PATH')) {
        $probe.EnvironmentVariables.Remove($name)
    }
    # 主窗口能启动并不能证明引擎、Lua 和 SQLite 驱动可用。
    $engine = [Diagnostics.ProcessStartInfo]::new()
    $engine.FileName = "$Program\SideraEngine.exe"
    $engine.WorkingDirectory = $Program
    $engine.Arguments = '--check-engine'
    $engine.UseShellExecute = $false
    $engine.CreateNoWindow = $true
    $engine.WindowStyle = 'Hidden'
    $engine.EnvironmentVariables['PATH'] = $probe.EnvironmentVariables['PATH']
    $engine.EnvironmentVariables.Remove('QT_PLUGIN_PATH')
    $process = [Diagnostics.Process]::Start($engine)
    try {
        if (-not $process.WaitForExit(15000)) { $process.Kill(); throw '新引擎启动超时' }
        if ($process.ExitCode -ne 0) { throw '新引擎启动验证失败' }
    } finally { $process.Dispose() }
    $process = [Diagnostics.Process]::Start($probe)
    try {
        $log = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(30000)) { $process.Kill(); throw '新版本启动超时' }
        if ($process.ExitCode -ne 0 -or $log.Result -notmatch 'Home first frame: PASS') { throw '新版本启动验证失败' }
        [IO.File]::WriteAllText("$Program\deployment-smoke.log",$log.Result)
    } finally { $process.Dispose() }
}

function Assert-ReleasePath([string]$Path) {
    $entry = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($entry -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '程序路径经过链接' }
}

function Get-ReleaseHash([string]$Path) {
    # 从其他版本的 PowerShell 启动客户端时，继承的模块路径可能不包含 Get-FileHash。
    $stream = [IO.File]::OpenRead($Path)
    try {
        $hash = [Security.Cryptography.SHA256]::Create()
        try { return [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-','') }
        finally { $hash.Dispose() }
    } finally { $stream.Dispose() }
}

function Get-ReleaseTransfer($Components,[string]$Program) {
    $transfer = @{ total=0L; done=0L; reuse=@{} }
    foreach ($component in $Components) {
        $needed = $false
        foreach ($file in $component.files) {
            $source = $Program
            foreach ($segment in $file.path.Split('/')) {
                $source += "\" + $segment
                Assert-ReleasePath $source
            }
            if ([IO.File]::Exists($source) -and (Get-ReleaseHash $source) -eq $file.sha256) {
                $transfer.reuse[$file.path] = $true
            } else { $needed = $true }
        }
        if ($needed) { $transfer.total += [long]$component.size }
    }
    return $transfer
}

function Copy-ReleaseComponent($Component,[string]$Program,[string]$Stage,[int]$Build,$Transfer) {
    $archive = $null
    $memory = $null
    try {
        foreach ($file in $Component.files) {
            $source = "$Program\$($file.path)"
            $target = "$Stage\$($file.path)"
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
            $part = $Program
            foreach ($segment in $file.path.Split('/')) {
                $part += "\$segment"
                Assert-ReleasePath $part
            }
            if ($Transfer.reuse[$file.path]) {
                [IO.File]::Copy($source,$target)
            } else {
                # 只报告实际替换的文件，供安装完成后判断当前窗口能否切换引擎。
                $file
                if (-not $archive) {
                    $Transfer.partial = Join-Path $Transfer.cache ($Component.sha256 + '.part')
                    $bytes = Read-ReleaseAsset "win-$Build/$($Component.name).zip" $Component.size $Transfer
                    $Transfer.done += $bytes.Length
                    Send-ReleaseProgress 0 $Transfer.done $Transfer.total
                    $hash = [Security.Cryptography.SHA256]::Create()
                    try { $sum = [BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','') }
                    finally { $hash.Dispose() }
                    if ($bytes.Length -ne $Component.size -or $sum -ne $Component.sha256) {
                        Assert-ReleasePath $Transfer.partial
                        [IO.File]::Delete($Transfer.partial)
                        throw '程序包校验失败'
                    }
                    $memory = [IO.MemoryStream]::new($bytes,$false)
                    $archive = [IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read)
                }
                # 只按签名清单指定的目标写文件，不使用压缩包提供的路径解压。
                $entry = $archive.GetEntry($file.path)
                if (-not $entry -or $entry.Length -ne $file.size) { throw '程序包文件不完整' }
                $inputStream = $entry.Open()
                try {
                    $outputStream = [IO.File]::Open($target,[IO.FileMode]::CreateNew)
                    try { $inputStream.CopyTo($outputStream) } finally { $outputStream.Dispose() }
                } finally { $inputStream.Dispose() }
            }
        }
    } finally {
        if ($archive) { $archive.Dispose() }
        if ($memory) { $memory.Dispose() }
    }
}

function Test-RegisteredInstall([string]$Install) {
    if ([IO.Path]::GetFileName($Install) -ne 'sideraygo-portable') { return $false }
    $parent = [IO.Path]::GetDirectoryName($Install)
    if ([IO.Path]::GetFileName($parent) -ne 'build') { return $false }
    $root = [IO.Path]::GetDirectoryName($parent)
    $registered = [Microsoft.Win32.Registry]::GetValue(
        'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Uninstall\SideraYGO','InstallLocation','')
    return $registered -eq $root -and [IO.File]::Exists("$root\SideraYGO.exe")
}

function Test-InstallerMetadata($Release) {
    return $Release.gitee -ceq 'xyk_one/SideraYGO' -and $Release.installer.sha256 -match '\A[a-f0-9]{64}\z' -and
        $Release.installer.size -match '\A[1-9][0-9]{0,8}\z' -and [long]$Release.installer.size -le 256MB
}

function Open-InstallerResponse($Http,[int]$Build) {
    $url = [uri]"https://gitee.com/xyk_one/SideraYGO/releases/download/build-$Build/SideraYGO-Setup-Build-$Build.exe"
    for ($attempt=0; $attempt -lt 6; $attempt++) {
        Test-ReleasePaused
        if ($url.Scheme -ne 'https' -or !$url.IsDefaultPort -or $url.UserInfo -or
            $url.Host -notin @('gitee.com','foruda.gitee.com')) { throw '安装包下载地址无效' }
        $reply = $Http.GetAsync($url,[Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if ([int]$reply.StatusCode -eq 200) { return $reply }
        try {
            if ([int]$reply.StatusCode -notin @(301,302,303,307,308) -or !$reply.Headers.Location) { throw '安装包下载失败' }
            $url = [uri]::new($url,$reply.Headers.Location)
        } finally { $reply.Dispose() }
    }
    throw '安装包重定向过多'
}

function Save-ReleaseInstaller([string]$Cache,$Release,[byte[]]$Response) {
    if (!(Test-InstallerMetadata $Release)) { throw '安装包信息无效' }
    $size = [long]$Release.installer.size
    $build = [int]$Release.build
    $exe = "$Cache\setup-$build.exe"
    $feed = "$Cache\setup-$build.json"
    foreach ($file in @($Cache,$exe,$feed)) { Assert-ReleasePath $file }
    [Console]::Out.WriteLine('SIDERA_FULL')
    Send-ReleaseProgress 0 0 $size
    if (![IO.File]::Exists($exe) -or ([IO.FileInfo]$exe).Length -ne $size -or (Get-ReleaseHash $exe) -ne $Release.installer.sha256) {
        $part = "$Cache\$([guid]::NewGuid().ToString('N')).tmp"
        $http = New-ReleaseHttp 20000
        $reply = $null
        try {
            $reply = Open-InstallerResponse $http $build
            if ($null -ne $reply.Content.Headers.ContentLength -and $reply.Content.Headers.ContentLength -ne $size) { throw '安装包大小不符' }
            $inputStream = $reply.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
            $outputStream = [IO.File]::Open($part,'CreateNew','Write','None')
            try {
                $buffer = [byte[]]::new(65536)
                $timer = [Diagnostics.Stopwatch]::StartNew()
                $reported = $received = 0L
                while ($true) {
                    Test-ReleasePaused
                    $read = $inputStream.ReadAsync($buffer,0,$buffer.Length)
                    if (!$read.Wait(20000)) { throw '安装包下载超时' }
                    if (!$read.Result) { break }
                    $received += $read.Result
                    if ($received -gt $size) { throw '安装包超出大小限制' }
                    $outputStream.Write($buffer,0,$read.Result)
                    if ($timer.ElapsedMilliseconds - $reported -ge 100) {
                        Send-ReleaseProgress 0 $received $size
                        $reported = $timer.ElapsedMilliseconds
                    }
                }
            } finally { $outputStream.Dispose() }
            Test-ReleasePaused
            if ($received -ne $size -or (Get-ReleaseHash $part) -ne $Release.installer.sha256) { throw '安装包校验失败' }
            [IO.File]::Delete($exe)
            [IO.File]::Move($part,$exe)
        } finally {
            if ($reply) { $reply.Dispose() }
            $http.Dispose()
            [IO.File]::Delete($part)
        }
    }
    Test-ReleasePaused
    Send-ReleaseProgress 0 $size $size
    Send-ReleaseProgress 1
    [IO.File]::Delete($feed)
    $file = [IO.File]::Open($feed,'CreateNew','Write','None')
    try { $file.Write($Response,0,$Response.Length) } finally { $file.Dispose() }
}

function Start-SilentInstaller([string]$Exe) {
    $info = [Diagnostics.ProcessStartInfo]::new($Exe,'/S')
    $info.UseShellExecute = $false
    $info.WorkingDirectory = [IO.Path]::GetDirectoryName($Exe)
    $process = [Diagnostics.Process]::Start($info)
    try {
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) { throw '安装未完成' }
    } finally { $process.Dispose() }
}

function Install-CachedRelease([string]$Program,[int]$Build) {
    $version = [IO.Path]::GetFileName($Program)
    $install = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($Program))
    if ($version -cnotmatch '^[a-f0-9]{32}$' -or $Program -ne "$install\versions\$version" -or
        !(Test-RegisteredInstall $install)) { throw '安装位置已改变' }
    $cache = "$install\.update-cache"
    $feed = "$cache\setup-$Build.json"
    $exe = "$cache\setup-$Build.exe"
    for ($path=$Program; $path; $path=[IO.Path]::GetDirectoryName($path)) { Assert-ReleasePath $path }
    foreach ($file in @($cache,$feed,$exe,"$Program\release.json","$install\current.txt")) { Assert-ReleasePath $file }
    if ([IO.File]::ReadAllText("$install\current.txt").Trim() -cne $version -or
        ([IO.FileInfo]$feed).Length -gt 2MB) { throw '安装版本已改变' }
    $state = [IO.File]::ReadAllText("$Program\release.json") | ConvertFrom-Json
    $release = Read-SignedRelease $state ([IO.File]::ReadAllBytes($feed))
    if (!(Test-InstallerMetadata $release) -or $Build -ne $release.build -or [int]$state.build -ge $Build) { throw '目标版本不匹配' }
    # 等待首页安全退出后再次验签。保持只读句柄直至安装器退出，阻止校验后替换。
    $guard = [IO.File]::Open($exe,'Open','Read','Read')
    try {
        if ($guard.Length -ne $release.installer.size -or (Get-ReleaseHash $exe) -ne $release.installer.sha256) { throw '安装包校验失败' }
        Start-SilentInstaller $exe
    } finally { $guard.Dispose() }
    $next = [IO.File]::ReadAllText("$install\current.txt").Trim()
    if ($next -cnotmatch '^[a-f0-9]{32}$' -or $next -ceq $version) { throw '未切换版本' }
    $new = "$install\versions\$next"
    if (([IO.File]::ReadAllText("$new\release.json") | ConvertFrom-Json).build -ne $Build) { throw '目标版本未安装' }
    try { Test-ReleaseStartup $new }
    catch {
        # 只有指针仍然指向刚装好的版本时才回退。
        $lock = [IO.File]::Open("$install\.release.lock",'OpenOrCreate','ReadWrite','None')
        try {
            if ([IO.File]::ReadAllText("$install\current.txt").Trim() -ceq $next) {
                $rollback = "$cache\$([guid]::NewGuid().ToString('N')).tmp"
                [IO.File]::WriteAllText($rollback,$version)
                [IO.File]::Replace($rollback,"$install\current.txt","$cache\$next.previous")
            }
        } finally { $lock.Dispose() }
        throw
    }
    [IO.File]::Delete($exe)
    [IO.File]::Delete($feed)
}

function Read-SignedRelease($State,[byte[]]$Response) {
    $envelope = [Text.Encoding]::UTF8.GetString($response) | ConvertFrom-Json
    $bytes = [Convert]::FromBase64String($envelope.manifest)
    $signature = [Convert]::FromBase64String($envelope.signature)
    $key = [Security.Cryptography.RSA]::Create()
    try {
        $key.FromXmlString($state.publicKey)
        if ($key.KeySize -lt 2048 -or -not $key.VerifyData($bytes,$signature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
            throw '客户端更新签名无效'
        }
    } finally { $key.Dispose() }
    $release = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    if ($release.format -cne 'SideraYGO-win-x64-1' -or $release.build -notmatch '^[1-9][0-9]*$') { throw '发行清单格式无效' }
    return $release
}

function Install-ClientRelease([string]$Program, [switch]$CheckOnly, [int]$ExpectedBuild) {
    $version = [IO.Path]::GetFileName($Program)
    $versions = [IO.Path]::GetDirectoryName($Program)
    $install = [IO.Path]::GetDirectoryName($versions)
    if ($version -cnotmatch '^[0-9a-f]{32}$' -or [IO.Path]::GetFileName($versions) -ne 'versions') { throw '程序版本目录无效' }
    for ($path=$Program; $path; $path=[IO.Path]::GetDirectoryName($path)) { Assert-ReleasePath $path }
    foreach ($path in @("$Program\release.json","$install\current.txt","$install\.release.lock")) { Assert-ReleasePath $path }
    $lock = [IO.File]::Open("$install\.release.lock",'OpenOrCreate','ReadWrite','None')
    try {
        if ([IO.File]::ReadAllText("$install\current.txt").Trim() -cne $version) { return }
        $state = [IO.File]::ReadAllText("$Program\release.json") | ConvertFrom-Json
        if ([int]$state.build -lt 1) { throw '本地发行版本无效' }
        $response = Read-ReleaseAsset 'sidera-win-x64.json' 2MB
        if ($null -eq $response) { return }
        $release = Read-SignedRelease $state $response
        $build = [int]$release.build
        if ($build -le [int]$state.build) { return }

        $paths = @{}
        $total = 0L
        foreach ($component in $release.components) {
            if ($component.name -cnotin @('client','engine','runtime','updater') -or
                $component.size -lt 1 -or $component.size -gt 256MB -or $component.sha256 -notmatch '^[a-f0-9]{64}$') { throw '组件无效' }
            foreach ($file in $component.files) {
                $name = $file.path
                $total += [long]$file.size
                if ($name -notmatch '^[a-z0-9_ +@.-]+(/[a-z0-9_ +@.-]+)*$' -or $name -match '(^|/)(con|prn|aux|nul|com\d|lpt\d)([./]|$)|[. ](/|$)' -or
                    $name -match '^(resources|deck|user|replay|release\.json|deployment-smoke\.log)(/|$)' -or $paths.ContainsKey($name) -or
                    $file.sha256 -notmatch '^[a-f0-9]{64}$' -or $file.size -lt 0 -or $total -gt 512MB -or $paths.Count -ge 10000) {
                    throw '程序清单包含无效路径、重复文件或异常大小'
                }
                $paths[$name] = $true
            }
        }
        foreach ($required in @('SideraYGO.exe','SideraEngine.exe','update-runtime.ps1','publish-runtime.ps1','cleanup-runtime.ps1','LICENSE','THIRD_PARTY_NOTICES.md')) {
            if (-not $paths.ContainsKey($required)) { throw '程序清单缺少必需文件' }
        }
        # 检查只读取签名清单。确认后重新验签，目标变化时再次询问。
        if ($CheckOnly -or ($ExpectedBuild -and $ExpectedBuild -ne $build)) {
            if ($release.gitee -is [string] -and $release.gitee -cmatch '\A[A-Za-z0-9_-]{1,64}/SideraYGO\z') {
                Write-Output "SIDERA_GITEE=$($release.gitee)"
            }
            if ($release.notes -is [string] -and $release.notes.Trim() -and [Text.Encoding]::UTF8.GetByteCount($release.notes) -le 16384) {
                Write-Output ('SIDERA_NOTES=' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($release.notes)))
            }
            Write-Output "SIDERA_AVAILABLE=$build"
            return
        }
        $next = [guid]::NewGuid().ToString('N')
        $stage = "$install\.package-$next"
        if (Test-Path -LiteralPath $stage) { throw '暂存目录已被占用' }
        [IO.Directory]::CreateDirectory($stage) | Out-Null
        try {
            $transfer = Get-ReleaseTransfer $release.components $Program
            $transfer.cache = "$install\.update-cache"
            Assert-ReleasePath $transfer.cache
            [void][IO.Directory]::CreateDirectory($transfer.cache)
            Send-ReleaseProgress 0 0 $transfer.total
            $transfer.installer = $ExpectedBuild -eq $build -and (Test-InstallerMetadata $release) -and (Test-RegisteredInstall $install)
            try {
                $changed = @(foreach ($component in $release.components) {
                    Copy-ReleaseComponent $component $Program $stage $build $transfer
                })
            } catch {
                if (!$transfer.useInstaller) { throw }
                Test-ReleasePaused
                Save-ReleaseInstaller $transfer.cache $release $response
                Write-Output "SIDERA_SETUP=$build"
                return
            }
            Test-ReleasePaused
            Send-ReleaseProgress 1
            foreach ($component in $release.components) {
                foreach ($file in $component.files) {
                    $target = "$stage\$($file.path)"
                    if (([IO.FileInfo]$target).Length -ne $file.size -or (Get-ReleaseHash $target) -ne $file.sha256) {
                        throw '程序文件校验失败'
                    }
                }
            }
            $state.PSObject.Properties.Remove('engineUpdate')
            # 日志是只读文本，不影响引擎独立切换。
            $changed = @($changed | Where-Object { $_.path -cne 'release-notes.txt' })
            if ($changed.Count -eq 1 -and $changed[0].path -ceq 'SideraEngine.exe') {
                $state | Add-Member -NotePropertyName engineUpdate -NotePropertyValue @{
                    from=$version; sha256=$changed[0].sha256
                }
            }
            $state.build = $build
            [IO.File]::WriteAllText("$stage\release.json",($state | ConvertTo-Json -Compress))
            Send-ReleaseProgress 2
            Test-ReleaseStartup $stage
            Send-ReleaseProgress 3
            & "$Program\publish-runtime.ps1" -InstallPath $install -StagingPath $stage -Version $next -ExpectedCurrent $version
            # 已切换后只清理本更新器的缓存，清理失败不能将成功误报成安装失败。
            try {
                Assert-ReleasePath $transfer.cache
                foreach ($part in [IO.Directory]::EnumerateFiles($transfer.cache,'*.part')) {
                    if ([IO.Path]::GetFileName($part) -match '^[a-f0-9]{64}\.part$') {
                        Assert-ReleasePath $part
                        [IO.File]::Delete($part)
                    }
                }
            } catch {}
            Write-Output "SIDERA_READY=$build"
        } finally {
            if ((Test-Path -LiteralPath $stage) -and [IO.Path]::GetDirectoryName($stage) -eq $install -and
                [IO.Path]::GetFileName($stage) -ceq ".package-$next") {
                Assert-ReleasePath $stage
                # 失败只回收本次清单文件和空目录，未知文件保留。
                $directories = @{}
                foreach ($name in @($paths.Keys) + @('release.json','deployment-smoke.log')) {
                    $path = $stage
                    foreach ($segment in $name.Split('/')) {
                        $path += "\$segment"
                        Assert-ReleasePath $path
                        if ([IO.Directory]::Exists($path)) { $directories[$path] = $true }
                    }
                    if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
                }
                foreach ($dir in $directories.Keys | Sort-Object Length -Descending) { [IO.Directory]::Delete($dir,$false) }
                [IO.Directory]::Delete($stage,$false)
            }
        }
    } finally { $lock.Dispose() }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($WaitForClient -gt 0 -and $ExpectedBuild -gt 0) {
        $client = Get-Process -Id $WaitForClient -ErrorAction SilentlyContinue
        if ($client -and !$client.WaitForExit(60000)) { exit 1 }
        $root = [IO.Path]::GetFullPath("$PSScriptRoot\..\..\..\..")
        try { Install-CachedRelease $PSScriptRoot $ExpectedBuild }
        catch { Write-Warning '完整包安装未完成。' }
        if (Test-RegisteredInstall "$root\build\sideraygo-portable") {
            $start = [Diagnostics.ProcessStartInfo]::new("$root\SideraYGO.exe")
            $start.WorkingDirectory = $root
            $start.UseShellExecute = $false
            [void][Diagnostics.Process]::Start($start)
        }
        return
    }
    try { Install-ClientRelease $PSScriptRoot -CheckOnly:($CheckOnly -or !$ExpectedBuild) -ExpectedBuild $ExpectedBuild }
    catch [OperationCanceledException] {
        if (!$PauseFile -or ![IO.File]::Exists($PauseFile)) { exit 1 }
        Write-Output 'SIDERA_PAUSED'
    }
    catch { Write-Warning '本次程序更新未完成，下次启动重试。'; exit 1 }
}
