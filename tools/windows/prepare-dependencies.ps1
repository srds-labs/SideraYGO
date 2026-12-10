param([string]$RepositoryRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
$ErrorActionPreference = 'Stop'
$RepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).Path
$cache = Join-Path $RepositoryRoot 'build/dependency-downloads'
New-Item -ItemType Directory -Path $cache -Force | Out-Null
function Install-Source($Name, $Url, $Hash, $Folder, $ExpectedFile) {
    $destination = Join-Path $RepositoryRoot $Name
    if (Test-Path -LiteralPath $destination) {
        if (-not (Test-Path -LiteralPath (Join-Path $destination $ExpectedFile))) { throw "已有 $Name 目录不完整，请检查；脚本不会覆盖它" }
        Write-Output "保留已有依赖：$Name"
        return
    }
    $archive = Join-Path $cache ([IO.Path]::GetFileName($Url))
    if (-not (Test-Path -LiteralPath $archive)) {
        & curl.exe --fail --location --retry 3 --output $archive $Url
        if ($LASTEXITCODE -ne 0) { throw "下载 $Name 失败" }
    }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $Hash) { throw "$Name 下载摘要不匹配：$archive" }
    $staging = Join-Path $cache ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $staging | Out-Null
    & tar -xf $archive -C $staging
    if ($LASTEXITCODE -ne 0) { throw "解压 $Name 失败" }
    $source = Join-Path $staging $Folder
    if (-not (Test-Path -LiteralPath (Join-Path $source $ExpectedFile))) { throw "$Name 源码不完整" }
    # 仅移动本次在缓存内创建的目录，不覆盖已有源码。
    if (-not ([IO.Path]::GetFullPath($source).StartsWith($cache + [IO.Path]::DirectorySeparatorChar))) { throw '暂存路径越界' }
    Move-Item -LiteralPath $source -Destination $destination
}
Install-Source 'event' 'https://github.com/libevent/libevent/releases/download/release-2.1.12-stable/libevent-2.1.12-stable.tar.gz' '92E6DE1BE9EC176428FD2367677E61CEFFC2EE1CB119035037A27D346B0403BB' 'libevent-2.1.12-stable' 'CMakeLists.txt'
Install-Source 'lua' 'https://www.lua.org/ftp/lua-5.4.8.tar.gz' '4F18DDAE154E793E46EEAB727C59EF1C0C0C2B744E7B94219710D76F530629AE' 'lua-5.4.8' 'src/lua.h'
Install-Source 'sqlite3' 'https://www.sqlite.org/2025/sqlite-amalgamation-3500100.zip' '41716B44AC8777188C4C3F1F370F01C9CB9E3B6428EB5C981D086C35DE2D9D3F' 'sqlite-amalgamation-3500100' 'sqlite3.h'
$audio = Join-Path $RepositoryRoot 'miniaudio'
if (-not (Test-Path -LiteralPath $audio)) {
    $staging = Join-Path $cache ('miniaudio-' + [guid]::NewGuid().ToString())
    & git clone --depth 1 --no-checkout https://github.com/mackron/miniaudio.git $staging
    if ($LASTEXITCODE -ne 0) { throw 'miniaudio 下载失败' }
    & git -C $staging fetch --depth 1 origin b04047d31e5e6184be728264c2e058772a6b963f
    if ($LASTEXITCODE -ne 0) { throw 'miniaudio 固定提交下载失败' }
    & git -C $staging checkout --detach b04047d31e5e6184be728264c2e058772a6b963f
    if ($LASTEXITCODE -ne 0) { throw 'miniaudio 版本校验失败' }
    Copy-Item -LiteralPath (Join-Path $staging 'extras/miniaudio_split/miniaudio.h') -Destination $staging
    Copy-Item -LiteralPath (Join-Path $staging 'extras/miniaudio_split/miniaudio.c') -Destination $staging
    if (-not ([IO.Path]::GetFullPath($staging).StartsWith($cache + [IO.Path]::DirectorySeparatorChar))) { throw '暂存路径越界' }
    Move-Item -LiteralPath $staging -Destination $audio
} elseif (-not (Test-Path -LiteralPath (Join-Path $audio 'miniaudio.c'))) { throw '已有 miniaudio 目录缺少 split 源码；未覆盖' }
& git -C $RepositoryRoot submodule update --init --recursive
if ($LASTEXITCODE -ne 0) { throw '子模块初始化失败' }
Write-Output 'Sidera 构建依赖已就绪；已有目录均保留。'
