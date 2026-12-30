"""核对已同步的 Gitee 标签，发布完整包。独立入口仅用于 Build 14 补传。"""
import argparse
import hashlib
from http.client import HTTPException
import json
import os
from pathlib import Path
import subprocess
import time
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen
import uuid

from tools.release_site import SETUP, digest

PROJECT = "xyk_one/SideraYGO"
REPO = f"https://gitee.com/{PROJECT}"
API = f"https://gitee.com/api/v5/repos/{PROJECT}/releases"
INSTALL = "已有旧版时请先退出游戏，保留原安装目录，无需卸载。"
OLD_LINE = f"Windows x64 · 下载附件 {SETUP}。{INSTALL}"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


class InterruptedWrite(RuntimeError):
    """未收到确定写入结果，不能直接重发。"""


def write(path, *, fields=None, file=None, method="POST"):
    token = os.environ.get("GITEE_TOKEN", "").strip()
    if not token:
        raise ValueError("缺少 GITEE_TOKEN，未写入 Gitee")
    if file is None:
        data = urlencode(dict(fields, access_token=token)).encode()
        mime = "application/x-www-form-urlencoded"
    else:
        name, content = file
        boundary = uuid.uuid4().hex
        mime = f"multipart/form-data; boundary={boundary}"
        data = (f'--{boundary}\r\nContent-Disposition: form-data; name="access_token"\r\n\r\n'
                f'{token}\r\n--{boundary}\r\nContent-Disposition: form-data; name="file"; '
                f'filename="{name}"\r\nContent-Type: application/octet-stream\r\n\r\n').encode()
        data += content + f"\r\n--{boundary}--\r\n".encode()
    request = Request(API + path, data=data, method=method, headers={"Content-Type": mime})
    try:
        with build_opener(NoRedirect()).open(request, timeout=90):
            pass
    except HTTPError as error:
        if error.code in (408, 500, 502, 503, 504):
            raise InterruptedWrite(f"Gitee 写入返回 HTTP {error.code}") from None
        raise RuntimeError(f"Gitee 写入返回 HTTP {error.code}，请核对发行记录后重试") from None
    except (OSError, HTTPException):
        raise InterruptedWrite("Gitee 写入中断，请核对发行记录后重试") from None


def verify_tag(build, commit):
    ref = f"refs/tags/build-{build}"
    env = {**os.environ, "GIT_TERMINAL_PROMPT": "0"}
    env.pop("GITEE_TOKEN", None)
    env.pop("GIT_ASKPASS", None)
    rows = subprocess.check_output(
        ["git", "-c", "credential.helper=", "ls-remote", REPO + ".git", ref, ref + "^{}"],
        env=env, encoding="utf-8", timeout=60)
    refs = {key: sha for sha, key in (row.split() for row in rows.splitlines())}
    if refs.get(ref + "^{}", refs.get(ref)) != commit:
        raise ValueError("请先核对并同步 Gitee 源码标签，禁止覆盖不同提交")


def release(build, commit):
    tag = f"build-{build}"
    try:
        with urlopen(f"{API}/tags/{tag}", timeout=30) as response:
            info = json.load(response)
    except HTTPError as error:
        if error.code == 404:
            return None
        raise
    # 标签已推送、发行尚未创建时，Gitee 也可能返回 HTTP 200 和 JSON null。
    if info is None:
        return None
    if (info["tag_name"] != tag or info["target_commitish"] != commit or info["prerelease"]
            or info["name"] != f"Sidera YGO · Build {build}" or not isinstance(info["id"], int)):
        raise ValueError("Gitee 发行记录与候选不符")
    return info


def verify_download(build, name, sha):
    with urlopen(f"{REPO}/releases/download/build-{build}/{name}", timeout=180) as response:
        if hashlib.file_digest(response, "sha256").hexdigest() != sha:
            raise ValueError("Gitee 附件与归档不符，保留原文件")


def ensure_record(build, commit, fields):
    for attempt in range(2):
        try:
            write("", fields=fields)
        except InterruptedWrite:
            time.sleep(2)
            verify_tag(build, commit)
            current = release(build, commit)
            if current is None:
                if attempt:
                    raise
                continue
            return current
        current = release(build, commit)
        if current is None:
            raise ValueError("Gitee 发行记录尚不可见")
        return current


def has_attachment(info, name):
    count = sum(a["name"] == name for a in info["assets"])
    if count > 1:
        raise ValueError("Gitee 有多个同名附件，暂停同步")
    return count == 1


def confirm_missing(build, name, sha):
    # 列表可能滞后，只有匿名直链也明确返回 404 才允许补传。
    try:
        verify_download(build, name, sha)
    except HTTPError as error:
        if error.code == 404:
            return
        raise
    raise ValueError("Gitee 附件可下载但尚未列出，暂停同步")


def upload_missing(build, commit, info, name, content, sha):
    for attempt in range(2):
        try:
            write(f"/{info['id']}/attach_files", file=(name, content))
            return
        except InterruptedWrite:
            if build == 14:
                raise
            time.sleep(2)
            verify_tag(build, commit)
            current = release(build, commit)
            if not current or current["id"] != info["id"] or current["body"] != info["body"]:
                raise ValueError("Gitee 发行记录在上传期间变化") from None
            if has_attachment(current, name):
                return  # 响应丢失。仍须由调用方完整下载并复核记录。
            if attempt:
                raise
            confirm_missing(build, name, sha)


def publish(build, commit, notes, installer, sha, *, dry_run=False):
    name = f"SideraYGO-Setup-Build-{build}.exe"
    content = installer.read_bytes()
    if installer.name != name or hashlib.sha256(content).hexdigest() != sha:
        raise ValueError("带版本号的安装包与归档不符")
    verify_tag(build, commit)
    info = release(build, commit)
    resuming = info is not None and build >= 15
    line = f"Windows x64 · 下载 {name}。" + ("两个安装包内容相同，任选一个即可。" if build == 14 else "") + INSTALL
    fields = dict(tag_name=f"build-{build}", name=f"Sidera YGO · Build {build}")
    if build == 14:
        if not info or SETUP not in {a["name"] for a in info["assets"]}:
            raise ValueError("Build 14 原发行或安装包缺失")
        verify_download(build, SETUP, sha)
        old, newline, rest = info["body"].partition("\n")
        if old.rstrip("\r") not in (line, OLD_LINE) or not newline or sha.upper() not in rest:
            raise ValueError("Build 14 说明已变化，暂停补传")
        body = line + ("\r" if old.endswith("\r") else "") + newline + rest
    else:
        body = f"{line}\n\n{notes.replace('• ', '- ')}\n\n安装包 SHA-256 为 {sha.upper()}。"
        if info is None and not dry_run:
            info = ensure_record(build, commit, dict(fields, target_commitish=commit, body=body))
        if info and info["body"].replace("\r\n", "\n") != body:
            raise ValueError("Gitee 已有说明不同，保留原文")
    if not info or not has_attachment(info, name):
        if dry_run:
            print("只读核验通过，待上传", name)
            return
        if resuming:
            confirm_missing(build, name, sha)
        upload_missing(build, commit, info, name, content, sha)
    verify_download(build, name, sha)
    current = release(build, commit)
    if not current or current["id"] != info["id"] or not has_attachment(current, name):
        raise ValueError("Gitee 附件列表核对失败")
    if current["body"] != info["body"]:
        raise ValueError("Gitee 说明在核验期间变化，暂停同步")
    if build == 14 and current["body"] != body:
        if dry_run:
            print("安装包已核验，待更新 Build 14 首行")
            return
        write(f"/{info['id']}", fields=dict(fields, body=body), method="PATCH")
        if release(build, commit)["body"] != body:
            raise ValueError("Gitee 首行更新未通过核验")
    verify_tag(build, commit)
    print(f"{REPO}/releases/tag/build-{build} · {name} · SHA-256 {sha}")


def backfill14(root, apply=False):
    commit = "8a47ba2308d4f57a27f24a3dbc81e75225d58011"
    sha = "d244866b7e6e069f2d4ec9840533ae3ed1012c36dbb38956a4f80cb12c62e831"
    info = json.loads((root / "inputs.json").read_bytes())
    if (info["build"] != 14 or info["sourceCommit"] != commit or info["rehearsal"] is not False
            or info["installerSha256"].lower() != sha or digest(root / SETUP) != sha):
        raise ValueError("需要原版 Build 14 正式归档")
    publish(14, commit, "", root / "SideraYGO-Setup-Build-14.exe", sha, dry_run=not apply)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--apply", action="store_true", help="补传 Build 14 并在核验后更新首行")
    args = parser.parse_args()
    backfill14(args.archive, args.apply)
