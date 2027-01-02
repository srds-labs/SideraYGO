#requires -Version 7.2
# 本机在锁版前检查已提交源码，或准备资源回归样本。两个入口都不构建、不上传。
[CmdletBinding()]
param(
    [Parameter(Mandatory,ParameterSetName='Source')][ValidateRange(29,2147483647)][int]$BuildNumber,
    [Parameter(ParameterSetName='Source')][string]$PreviousRelease,
    [Parameter(Mandatory,ParameterSetName='Fixture')][string]$FixtureSource
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
if ($PSCmdlet.ParameterSetName -eq 'Source') {
    $prior = if ($BuildNumber -eq 30) { 28 } else { $BuildNumber - 1 }
    if (!$PreviousRelease) { $PreviousRelease = "$env:LOCALAPPDATA/SRDS/SideraYGO-Releases/win-$prior" }
    $folder = (Resolve-Path -LiteralPath $PreviousRelease).Path
    $envelope = Get-Content -Raw -LiteralPath "$folder/assets/sidera-win-x64.json" | ConvertFrom-Json
    $bytes = [Convert]::FromBase64String($envelope.manifest)
    $key = [Security.Cryptography.RSA]::Create()
    try {
        $key.FromXmlString([IO.File]::ReadAllText("$PSScriptRoot/release-public.xml").Trim())
        if (!$key.VerifyData($bytes,[Convert]::FromBase64String($envelope.signature),'SHA256',[Security.Cryptography.RSASignaturePadding]::Pkcs1) -or
            ([Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json).build -ne $prior) {
            throw '上版归档签名或构建号不匹配'
        }
    } finally { $key.Dispose() }
    # 按实际发行的 ZIP 对照，包含上版比 Git 基线额外交付的文件。仅检查 HEAD，不替代正式构建。
    Push-Location $root
    try {
        @'
import json, sys
from pathlib import Path
from tools.check_release_source import check_source_features, digest, git, losses, previous_build, read_archive

folder, number = Path(sys.argv[1]), int(sys.argv[2])
prior = previous_build(number)
meta = json.loads((folder / 'inputs.json').read_text(encoding='utf-8-sig'))
raw = (folder / f'source-{prior}.zip').read_bytes()
if meta['build'] != prior or digest(raw) != meta['sourceSha256'].lower():
    sys.exit('Previous source archive checksum or build mismatch')
tag = f'refs/tags/build-{prior}'
refs = {name: sha for sha, name in (line.split() for line in
        git('ls-remote', '--exit-code', 'origin', tag, tag + '^{}').decode().splitlines())}
revision = refs.get(tag + '^{}', refs[tag])
if revision != meta['sourceCommit']:
    sys.exit('Previous source tag mismatch')
head = git('rev-parse', 'HEAD').decode().strip()
print(f'Comparing Build {prior} ({revision}) to committed HEAD {head}', flush=True)
base = read_archive(git('archive', '--format=zip', revision))
current = read_archive(git('archive', '--format=zip', head))
check_source_features(current)
print('Checked required feature markers in committed QML')
issues = losses(read_archive(raw), base, current)
review = current.get(f'docs/release-notes/{number}.removals.txt', b'').decode().splitlines()
accepted = {line.strip() for line in review if line.strip() and not line.startswith('#')}
if issues != accepted:
    sys.exit('Unreviewed removals or stale exceptions:\n' + '\n'.join(sorted(issues ^ accepted)))
print(f'Checked removals against previous source: {len(issues)} reviewed')
'@ | python -B - $folder $BuildNumber
        if ($LASTEXITCODE) { throw '请先核对上版源码、移除项与已审清单，尚未锁版。' }
    } finally { Pop-Location }
    return
}

# 用白名单从单个快照复制，拒绝旧库、混搭脚本及额外文件。
$source = (Resolve-Path -LiteralPath $FixtureSource).Path
$target = Join-Path $root 'build/release-data'
@'
import hashlib, os, pathlib, stat, sys, tempfile

source, target = map(pathlib.Path, sys.argv[1:])
# Build 28 的 15,250 张官方卡库及同快照的脚本、禁限和文本。
pinned = '5f10187a72918a7e68cb006654ba0f91b4c2d9f3c2393261858efa79b4463b20'
deck = ('#created by Sidera release tests\n#main\n' + '89631139\n' * 40 + '#extra\n!side\n').encode()

def plain(path, directory=False):
    attrs = path.lstat()
    if (getattr(attrs, 'st_file_attributes', 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT or
            not (stat.S_ISDIR if directory else stat.S_ISREG)(attrs.st_mode)):
        raise ValueError(f'Not a plain fixture entry: {path.name}')

def verify(folder, output=None):
    plain(folder, True)
    plain(folder / 'script', True)
    for name in ('c91488070.lua', 'c70686400.lua'):
        plain(folder / 'script' / name)
    scripts = sorted((folder / 'script').glob('*.lua'))
    if len(scripts) != 13719:
        raise ValueError('Expected the 13719 pinned scripts')
    if output is None:
        plain(folder / 'deck', True)
        plain(folder / 'deck/Sidera-test.ydk')
        if ({p.name for p in folder.iterdir()} != {'cards.cdb', 'lflist.conf', 'strings.conf', 'script', 'deck'}
                or len(list((folder / 'script').iterdir())) != len(scripts)
                or len(list((folder / 'deck').iterdir())) != 1
                or (folder / 'deck/Sidera-test.ydk').read_bytes() != deck):
            raise ValueError('Unexpected data in isolated test fixture')
    result = hashlib.sha256()
    for item in [folder / 'cards.cdb', folder / 'lflist.conf', folder / 'strings.conf', *scripts]:
        plain(item)
        relative = item.relative_to(folder)
        data = item.read_bytes()
        result.update(relative.as_posix().encode() + b'\0' + hashlib.sha256(data).digest())
        if output is not None:
            (output / relative).write_bytes(data)
    if result.hexdigest() != pinned:
        raise ValueError('Fixture checksum mismatch')

target.parent.mkdir(exist_ok=True)
plain(target.parent, True)
if os.path.lexists(target):
    verify(target)
else:
    with tempfile.TemporaryDirectory(dir=target.parent, prefix='release-data-') as staging:
        tmp = pathlib.Path(staging) / 'fixture'
        (tmp / 'script').mkdir(parents=True)
        verify(source, tmp)
        (tmp / 'deck').mkdir()
        (tmp / 'deck/Sidera-test.ydk').write_bytes(deck)
        tmp.rename(target)
print('Verified release fixture: 15250 cards, 13719 scripts, ' + pinned)
'@ | python -B - $source $target
if ($LASTEXITCODE) { throw '发行回归样本缺失、过旧或不完整。请核对固定快照，保留已有数据，不要混搭卡库和脚本。' }
Write-Output "DataRoot: $target"
