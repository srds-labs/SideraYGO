#requires -Version 7.2
# 在 GitHub 托管的 Windows 环境中生成候选。仅需公钥，不接触发布主机。
param(
    [Parameter(Mandatory)][ValidateRange(14,2147483647)][int]$BuildNumber,
    [string]$HotfixTests = '',
    [switch]$Rehearsal,
    [switch]$DownloadOnly,
    [switch]$UseDownloadedPrevious
)
$ErrorActionPreference = 'Stop'
if ($DownloadOnly -and $UseDownloadedPrevious) { throw '不可同时下载和复用前版归档' }
$root = (Resolve-Path "$PSScriptRoot/../..").Path
Set-Location $root
# Build 20、26 和 29 未正式发行，仅它们的后一版跳过对应的构建号。
$prior = if ($BuildNumber -eq 21) { 19 } elseif ($BuildNumber -eq 27) { 25 } elseif ($BuildNumber -eq 30) { 28 } else { $BuildNumber - 1 }
$previous = "$root/build/prior-$prior"
$target = "$root/build/candidate"
$feed = 'sidera-win-x64.json'
$repo = 'srds-labs/SideraYGO'
$base = "$previous/assets"
if (!$UseDownloadedPrevious) {
    New-Item -ItemType Directory -Path $base | Out-Null
    & gh release download "build-$prior" -R $repo -D $previous -p inputs.json -p "source-$prior.zip" -p $feed
    if ($LASTEXITCODE) { throw '下载上版归档失败' }
    Move-Item -LiteralPath "$previous/$feed" -Destination $base
    if ($DownloadOnly) { return }
}
$priorInputs = Get-Content -Raw -LiteralPath "$previous/inputs.json" | ConvertFrom-Json
$priorCommit = git rev-parse "refs/tags/build-$prior^{commit}"
if ($LASTEXITCODE -or $priorCommit -cne $priorInputs.sourceCommit) { throw '上版标签不匹配' }
Invoke-WebRequest "https://ygo.xyk.one/sidera/updates/$feed" -OutFile "$previous/live.json"
$liveHash = (Get-FileHash "$previous/live.json").Hash
if ($liveHash -ne (Get-FileHash "$base/$feed").Hash) { throw 'GitHub 上版与正式更新源不一致' }
$runtime = "$root/build/sideraygo-portable"
$id = [IO.File]::ReadAllText("$runtime/current.txt").Trim()
if ($id -cnotmatch '^[0-9a-f]{32}$') { throw '无效的运行包' }
$extra = @{}
if ($Rehearsal) {
    $extra.NotesPath = "$root/build/rehearsal.txt"
    [IO.File]::WriteAllText($extra.NotesPath,"【发布演练】" + [char]10 + "• 仅用于自动化验证。")
}
$key = [Security.Cryptography.RSA]::Create()
try {
    $key.FromXmlString([IO.File]::ReadAllText("$PSScriptRoot/release-public.xml").Trim())
    & "$PSScriptRoot/prepare-release.ps1" -PackageDirectory "$runtime/versions/$id" -OutputDirectory $target @extra -BuildNumber $BuildNumber -PreviousRelease $previous -SigningKey $key -StageOnly
} finally { $key.Dispose() }
$nsis = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'NSIS/makensis.exe'
if (!(Test-Path -LiteralPath $nsis)) { $nsis = (Get-Command makensis.exe).Source }
& "$PSScriptRoot/prepare-installer.ps1" -ReleaseDirectory $target -MakeNSIS $nsis -StageOnly
$meta = Get-Content -Raw "$target/inputs.json" | ConvertFrom-Json -AsHashtable
if ($meta.sourceCommit -cne $env:GITHUB_SHA) { throw '构建提交不匹配' }
$meta.previousManifestSha256 = $liveHash
$meta.runId = $env:GITHUB_RUN_ID
$meta.rehearsal = $Rehearsal.IsPresent
$meta.hotfixTests = $HotfixTests
$meta.installerSha256 = (Get-FileHash "$target/SideraYGO-Setup.exe").Hash
# 完整安装包生成后才有最终摘要。将其写入同一份待签名载荷，旧助手忽略新增字段。
$payload = Get-Content -Raw "$target/manifest.bin" | ConvertFrom-Json -AsHashtable
$payload.installer = @{ size=(Get-Item "$target/SideraYGO-Setup.exe").Length; sha256=$meta.installerSha256 }
[IO.File]::WriteAllText("$target/manifest.bin",($payload | ConvertTo-Json -Compress -Depth 8))
$meta.manifestPayloadSha256 = (Get-FileHash "$target/manifest.bin").Hash
[IO.File]::WriteAllText("$target/inputs.json",($meta | ConvertTo-Json -Depth 8))
# 只跳过对 ZIP 和 NSIS 安装包的二次压缩。portable 内的程序与 DLL 保持原压缩率。
$bundle = [IO.Compression.ZipFile]::Open("$root/build/candidate.zip",'Create')
try {
    # 与 CreateFromDirectory 一致，保留 windeployqt 生成的空插件目录。
    foreach ($directory in [IO.Directory]::EnumerateDirectories($target, '*', [IO.SearchOption]::AllDirectories)) {
        if (![IO.Directory]::GetFileSystemEntries($directory).Length) {
            $entry = $bundle.CreateEntry([IO.Path]::GetRelativePath($target,$directory).Replace('\','/') + '/')
            $entry.LastWriteTime = [IO.Directory]::GetLastWriteTime($directory)
        }
    }
    foreach ($file in [IO.Directory]::EnumerateFiles($target, '*', [IO.SearchOption]::AllDirectories)) {
        $path = [IO.Path]::GetRelativePath($target,$file).Replace('\','/')
        $level = if ($path -like '*.zip' -or $path -eq 'SideraYGO-Setup.exe') {
            [IO.Compression.CompressionLevel]::NoCompression
        } else { [IO.Compression.CompressionLevel]::Optimal }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($bundle,$file,$path,$level)
    }
} finally { $bundle.Dispose() }
