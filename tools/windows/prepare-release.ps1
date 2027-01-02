#requires -Version 7.2
# 仅在新目录生成发行材料。不接收私钥文本，不访问网络。
param(
    [Parameter(Mandatory)][string]$PackageDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][ValidateRange(1,2147483647)][int]$BuildNumber,
    [Parameter(Mandatory)][Security.Cryptography.RSA]$SigningKey,
    [string]$EnginePath,
    [string]$PreviousRelease,
    [switch]$StageOnly,
    [string]$NotesPath = (Join-Path $PSScriptRoot "../../docs/release-notes/$BuildNumber.txt"),
    [string]$Launcher = (Join-Path $PSScriptRoot '../../SideraYGO.exe')
)
$ErrorActionPreference = 'Stop'
# 日志按构建号归档，避免沿用上一版。签名清单、安装目录和群公告共用正文。
$notes = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $NotesPath).Path,[Text.UTF8Encoding]::new($false,$true)).Replace("`r`n","`n").Trim()
if ([Text.Encoding]::UTF8.GetByteCount($notes) -gt 16384 -or $notes -notmatch '(?m)^• \S' -or
    ($notes -split "`n" | Where-Object { $_ -notmatch '^(【[^】]+】|• \S.*)$' })) {
    throw '更新日志需使用【分组】和逐行的 • 条目，UTF-8 正文最多 16 KiB'
}
$package = (Resolve-Path -LiteralPath $PackageDirectory).Path.TrimEnd('\')
$output = [IO.Path]::GetFullPath($OutputDirectory)
if ($SigningKey.KeySize -lt 2048 -or (Test-Path -LiteralPath $output) -or
    $output.StartsWith($package + '\',[StringComparison]::OrdinalIgnoreCase)) { throw '需要独立的新输出目录及 RSA 发布签名密钥' }
$smoke = [regex]::Match([IO.File]::ReadAllText("$package\deployment-smoke.log"),'(Sidera YGO smoke test|Home first frame): PASS')
if (-not $smoke.Success) { throw '运行包未通过离屏验证' }
foreach ($name in @('SideraYGO.exe','SideraEngine.exe','LICENSE','THIRD_PARTY_NOTICES.md')) {
    if (-not [IO.File]::Exists("$package\$name")) { throw "缺少 $name" }
}
# 发行用上一版实际归档核对。旧版 Build 2 仅用于 CI 中的一次性签名夹具。
if ($BuildNumber -ge 13) {
    if (!$PreviousRelease) { throw '请用 -PreviousRelease 指定上一版正式发行归档' }
    $prior = (Resolve-Path -LiteralPath $PreviousRelease).Path
    $previousEnvelope = Get-Content -Raw -LiteralPath "$prior/assets/sidera-win-x64.json" | ConvertFrom-Json
    $priorBytes = [Convert]::FromBase64String($previousEnvelope.manifest)
    if (!$SigningKey.VerifyData($priorBytes,[Convert]::FromBase64String($previousEnvelope.signature),
            [Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
        throw '上一版清单签名与本次发布公钥不一致'
    }
    $previous = [Text.Encoding]::UTF8.GetString($priorBytes) | ConvertFrom-Json
    # Build 20、26 和 29 未正式发行，与候选下载和源码校验使用同一前版。
    $expectedPrevious = if ($BuildNumber -eq 21) { 19 } elseif ($BuildNumber -eq 27) { 25 } elseif ($BuildNumber -eq 30) { 28 } else { $BuildNumber - 1 }
    if ($previous.build -ne $expectedPrevious) { throw '上一版清单构建号不匹配' }
    & python -B "$PSScriptRoot/../check_release_source.py" $prior $BuildNumber "$package/SideraYGO.exe" $output
    if ($LASTEXITCODE) { throw '发布前源码或运行包检查失败，停止签名' }
}
$version = [guid]::NewGuid().ToString('N')
$install = "$output\portable\build\sideraygo-portable"
$program = "$install\versions\$version"
$assets = "$output\assets"
$componentsPath = "$assets\win-$BuildNumber"
[IO.Directory]::CreateDirectory($program) | Out-Null
[IO.Directory]::CreateDirectory($componentsPath) | Out-Null
Copy-Item -LiteralPath $Launcher -Destination "$output\portable\SideraYGO.exe"
[IO.File]::WriteAllText("$install\current.txt", $version + [Environment]::NewLine)
# 只取 Package 产物。程序目录误放资源、账号或玩家文件时中止。
foreach ($item in Get-ChildItem -LiteralPath $package -Recurse -Force) {
    $path = [IO.Path]::GetRelativePath($package,$item.FullName).Replace('\','/')
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $path -notmatch '^(Sidera(YGO|Engine)\.exe|[\w.-]+\.dll|LICENSE|THIRD_PARTY_NOTICES\.md|deployment-smoke\.log|(generic|iconengines|imageformats|licenses|networkinformation|platforms|qml|qmltooling|sqldrivers|tls)(/.*)?)$' -or
        $path -match '(^|/)(resources|user|deck|replay|\.env)(/|$)|\.(ydk|yrp|cdb|key|pem|pfx|ini)$') { throw "运行包中存在未确认的文件或目录 $path" }
    if ($item.PSIsContainer) { [IO.Directory]::CreateDirectory("$program\$path") | Out-Null }
    elseif ($path -ne 'deployment-smoke.log') { [IO.File]::Copy($item.FullName,"$program\$path") }
}
# 可复用上一版的干净 Package，仅替换发行副本中的引擎。CI 产物不写回开发目录。
if ($EnginePath) {
    $engine = Get-Item -LiteralPath $EnginePath
    if ($engine.PSIsContainer -or $engine.Name -cne 'SideraEngine.exe' -or
        ($engine.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '需要经过验证的 SideraEngine.exe' }
    [IO.File]::Copy($engine.FullName,"$program\SideraEngine.exe",$true)
}
# Windows PowerShell 5.1 读取带 BOM 的 UTF-8 脚本。
foreach ($script in @('update-runtime.ps1','publish-runtime.ps1','cleanup-runtime.ps1')) {
    [IO.File]::WriteAllText("$program\$script",[IO.File]::ReadAllText("$PSScriptRoot\$script"),[Text.UTF8Encoding]::new($true))
}
[IO.File]::WriteAllText("$program\release-notes.txt",$notes)
[IO.File]::WriteAllText("$output\SideraYGO-Build-$BuildNumber.txt","Sidera YGO · Build $BuildNumber 更新日志`n`n$notes".Replace("`n","`r`n"))
$state = @{ build=$BuildNumber; publicKey=$SigningKey.ToXmlString($false) } | ConvertTo-Json -Compress
$files = Get-ChildItem -LiteralPath $program -File -Recurse | Group-Object {
    switch -Wildcard ($_.Name) {
        'SideraYGO.exe' { 'client' }
        'SideraEngine.exe' { 'engine' }
        'release-notes.txt' { 'updater' }
        '*.ps1' { 'updater' }
        default { 'runtime' }
    }
}
$components = foreach ($group in $files) {
    $archive = "$componentsPath\$($group.Name).zip"
    $zip = [IO.Compression.ZipFile]::Open($archive, 'Create')
    try {
        $entries = foreach ($file in $group.Group) {
            $path = [IO.Path]::GetRelativePath($program,$file.FullName).Replace('\','/')
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$file.FullName,$path) | Out-Null
            @{ path=$path; sha256=(Get-FileHash -LiteralPath $file.FullName).Hash; size=$file.Length }
        }
    } finally { $zip.Dispose() }
    @{ name=$group.Name; files=@($entries); size=([IO.FileInfo]$archive).Length; sha256=(Get-FileHash -LiteralPath $archive).Hash }
}
$payload = @{ format='SideraYGO-win-x64-1'; build=$BuildNumber; notes=$notes; components=@($components) }
# 每次发行显式启用，避免沿用上版镜像链接。只签署项目路径，不接受自定义下载域名。
$mirror = [IO.Path]::ChangeExtension($NotesPath,'gitee.txt')
if (Test-Path -LiteralPath $mirror -PathType Leaf) {
    $project = [IO.File]::ReadAllText($mirror).Trim()
    if ($project -cnotmatch '\A[A-Za-z0-9_-]{1,64}/SideraYGO\z') { throw 'Gitee 镜像项目路径错误' }
    $payload.gitee = $project
}
$manifest = $payload | ConvertTo-Json -Depth 6 -Compress
$bytes = [Text.Encoding]::UTF8.GetBytes($manifest)
if ($BuildNumber -ge 13) {
    $inputs = Get-Content -Raw -LiteralPath "$output/inputs.json" | ConvertFrom-Json
    if ((Get-FileHash -LiteralPath "$program/SideraYGO.exe").Hash -ne $inputs.clientSha256) {
        throw '检查后主程序发生变化，停止签名'
    }
}
if ($StageOnly) {
    [IO.File]::WriteAllBytes("$output/manifest.bin",$bytes)
    Write-Output '待本机签名，未生成发布清单'
} else {
    $signature = $SigningKey.SignData($bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $envelope = @{ manifest=[Convert]::ToBase64String($bytes); signature=[Convert]::ToBase64String($signature) } | ConvertTo-Json -Compress
    [IO.File]::WriteAllText("$assets\sidera-win-x64.json",$envelope)
}
[IO.File]::WriteAllText("$program\release.json",$state)
# 不将开发机路径等本地日志信息带入发行目录。
[IO.File]::WriteAllText("$program\deployment-smoke.log",$smoke.Value)
# 首装包只能从 portable 创建，永远放在更新源目录之外。
$installer = "$output\SideraYGO-win-x64-$BuildNumber.zip"
[IO.Compression.ZipFile]::CreateFromDirectory("$output\portable",$installer)
Write-Output "首装包 $installer"
Write-Output "更新文件 $assets （仅本地生成，未上传或发布）"
