param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$QtPath, [Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference = 'Stop'
$notices = Join-Path $Destination 'licenses'
New-Item -ItemType Directory -Path $notices -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'LICENSE') -Destination $Destination
Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'THIRD_PARTY_NOTICES.md') -Destination $Destination
$files = @{
    'ocgcore/LICENSE' = 'ocgcore-LICENSE.txt'
    'script/LICENSE' = 'card-scripts-LICENSE.txt'
    'event/LICENSE' = 'libevent-LICENSE.txt'
    'lua/src/lua.h' = 'Lua-license-and-header.h'
    'miniaudio/miniaudio.h' = 'miniaudio-license-and-header.h'
    'sqlite3/sqlite3.h' = 'sqlite-license-and-header.h'
    'libarchive/COPYING' = 'libarchive-COPYING.txt'
    'zstd/LICENSE' = 'zstd-LICENSE.txt'
    'client-qt/qml/art/Oxanium-LICENSE.txt' = 'Oxanium-LICENSE.txt'
}
foreach ($item in $files.GetEnumerator()) { Copy-Item -LiteralPath (Join-Path $RepositoryRoot $item.Key) -Destination (Join-Path $notices $item.Value) }
if (Test-Path -LiteralPath (Join-Path $QtPath 'sbom')) { Copy-Item -LiteralPath (Join-Path $QtPath 'sbom') -Destination (Join-Path $notices 'qt-sbom') -Recurse -Force }
