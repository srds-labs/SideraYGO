"""在更新源主机上校验暂存目录，按清单摘要有条件地切换或恢复。"""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys

FEED = "sidera-win-x64.json"
SETUP = "SideraYGO-Setup.exe"
COMPONENTS = {"client", "engine", "runtime", "updater"}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_version(folder, manifest, feed_hash, exe_hash):
    parts = manifest["components"]
    if len(parts) != 4 or {c["name"] for c in parts} != COMPONENTS:
        raise ValueError("组件列表错误")
    for component in parts:
        path = folder / (component["name"] + ".zip")
        if path.stat().st_size != component["size"] or digest(path) != component["sha256"].lower():
            raise ValueError(f"组件损坏 {path.name}")
    installer = folder / "installer"
    meta = json.loads((installer / "installer.json").read_bytes())
    exe = installer / SETUP
    if (meta["build"] != manifest["build"] or meta["size"] != exe.stat().st_size
            or meta["manifestSha256"].lower() != feed_hash or meta["sha256"].lower() != exe_hash
            or digest(exe) != exe_hash):
        raise ValueError("网站安装包或校验记录不一致")


def apply(root, action, build, nonce, previous, expected, exe_hash):
    if (not re.fullmatch("[a-f0-9]{32}", nonce) or build < 14 or
            not all(re.fullmatch("[a-f0-9]{64}", h) for h in (previous, expected, exe_hash))):
        raise ValueError("构建或摘要不合法")
    current = root / FEED
    stage = root / f".stage-{build}-{nonce}"
    backup = stage / "previous.json"
    if action == "rollback":
        if digest(current) != expected or digest(backup) != previous:
            raise ValueError("当前清单或备份已变化，不覆盖")
        shutil.copy2(backup, stage / "restore.json")
        os.replace(stage / "restore.json", current)
        return
    if digest(current) != previous:
        raise ValueError("上版清单已变化")
    version = f"win-{build}"
    target = root / version
    if action == "init":
        reuse = target.exists()
        stage.mkdir()
        if not reuse:
            (stage / version / "installer").mkdir(parents=True)
        shutil.copy2(current, backup)
        if digest(backup) != previous:
            raise ValueError("备份校验失败")
        return "reuse" if reuse else "upload"
    feed = stage / FEED
    if digest(feed) != expected or digest(backup) != previous:
        raise ValueError("清单或备份校验失败")
    manifest = json.loads(base64.b64decode(json.loads(feed.read_bytes())["manifest"], validate=True))
    if manifest["build"] != build or manifest["format"] != "SideraYGO-win-x64-1":
        raise ValueError("清单版本错误")
    if action == "stage":
        temporary = stage / version
        feed.chmod(0o640)
        if temporary.exists():
            verify_version(temporary, manifest, expected, exe_hash)
            for path in temporary.rglob("*"):
                if path.is_file():
                    path.chmod(0o640)
            if not target.exists():
                temporary.rename(target)
    elif action != "switch":
        raise ValueError("未知操作")
    verify_version(target, manifest, expected, exe_hash)
    if action == "switch":
        if digest(current) != previous:
            raise ValueError("正式清单已变化")
        os.replace(feed, current)


if __name__ == "__main__":
    import fcntl
    os.umask(0o027)
    directory = Path("/srv/sidera-updates")
    with (directory / ".release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        result = apply(directory, sys.argv[1], int(sys.argv[2]), *sys.argv[3:])
        if result:
            print(result)
