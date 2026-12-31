"""正式候选取件与签名后同步，由 publish-release.ps1 分阶段调用。"""
import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.request import Request, urlopen
import uuid
import zipfile

from tools import gitee_release as gitee
from tools.release_site import FEED, SETUP, digest, verify_version

REPO = "srds-labs/SideraYGO"
ORIGIN = "https://ygo.xyk.one"
UPDATES = ORIGIN + "/sidera/updates/"
SITE = ORIGIN + "/tools/sidera/"
REMOTE = "/srv/sidera-updates"


def gh(*args):
    return subprocess.check_output(["gh", *args], encoding="utf-8").strip()


def api(path, *args):
    return json.loads(gh("api", f"repos/{REPO}/{path}", *args))


def download_artifact(identity, size, target):
    command = ["gh", "api", f"repos/{REPO}/actions/artifacts/{identity}/zip"]
    # 以二进制形式接收，认证及跳转均交给 gh，避免记录临时下载地址。
    block = 16 * 1024 * 1024
    if size <= block:
        with target.open("xb") as out:
            subprocess.run(command, check=True, stdout=out, stderr=subprocess.DEVNULL, timeout=240)
        return

    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        def fetch_part(start, end):
            part = Path(tmp) / str(start)
            with part.open("xb") as out:
                subprocess.run([*command, "-H", f"Range: bytes={start}-{end}"], check=True,
                               stdout=out, stderr=subprocess.DEVNULL, timeout=420 if start == 0 else 240)
            if start == 0 and part.stat().st_size == size:
                # 线路忽略 Range，已取得整包。不要再发起分段请求。
                part.rename(target)
                return
            if part.stat().st_size != end - start + 1:
                raise ValueError("候选分段下载长度错误")

        probe = 64 * 1024
        fetch_part(0, probe - 1)
        if target.exists():
            return
        starts = range(probe, size, block)
        parallel(fetch_part, [(start, min(start + block, size) - 1) for start in starts])
        with target.open("xb") as out:
            for start in [0, *starts]:
                with (Path(tmp) / str(start)).open("rb") as part:
                    shutil.copyfileobj(part, out)


def receive_candidate(directory, run_id, commit, started):
    # GitHub 的 digest 对应下载的外层制品。内层 candidate.zip 每次都另验来源证明。
    result = api(f"actions/runs/{run_id}/artifacts?name=candidate")
    if result["total_count"] != 1 or len(result["artifacts"]) != 1:
        raise ValueError("正式候选缺失或不唯一")
    artifact = result["artifacts"][0]
    run = artifact["workflow_run"]
    if (artifact["name"] != "candidate" or artifact["expired"] is not False
            or run["id"] != run_id or run["head_sha"] != commit
            or datetime.fromisoformat(artifact["created_at"]) < datetime.fromisoformat(started)
            or not isinstance(artifact["size_in_bytes"], int) or artifact["size_in_bytes"] < 1
            or not isinstance(artifact["id"], int) or not re.fullmatch("sha256:[a-f0-9]{64}", artifact["digest"])):
        raise ValueError("候选已过期或与本次构建不符")
    identity = artifact["id"]
    sha = artifact["digest"][7:]
    cache = directory.parent / "candidate-cache"
    cache.mkdir(exist_ok=True)
    saved = cache / f"{run_id}-{identity}-{sha}.zip"
    source_path = saved
    if not saved.exists():
        source_path = directory / "artifact.part"
        download_artifact(identity, artifact["size_in_bytes"], source_path)
    else:
        print(f"复核候选缓存 RunId {run_id} · 制品 {identity}")
    with source_path.open("rb") as stream:
        if (source_path.stat().st_size != artifact["size_in_bytes"]
                or hashlib.file_digest(stream, "sha256").hexdigest() != sha):
            raise ValueError("制品下载或缓存摘要不符，请隔离损坏文件后重试")
        stream.seek(0)
        with zipfile.ZipFile(stream) as archive:
            if archive.namelist() != ["candidate.zip"]:
                raise ValueError("候选制品内容异常")
            with archive.open("candidate.zip") as source, (directory / "candidate.zip").open("xb") as out:
                shutil.copyfileobj(source, out)
    if source_path != saved:
        source_path.rename(saved)


def fetch(url):
    with urlopen(url, timeout=120) as response:
        return response.read()


def verify_url(url, sha):
    if hashlib.sha256(fetch(url)).hexdigest() != sha:
        raise ValueError("公网文件校验失败 " + url)


def parallel(function, jobs):
    # 同一批独立工作全部收尾并检查结果后，才能进入下一个发布步骤。
    with ThreadPoolExecutor(max_workers=4) as pool:
        pending = [pool.submit(function, *args) for args in jobs]
        for task in pending:
            task.result()


def verify_live(build, feed_hash, exe_hash, size):
    verify_url(UPDATES + FEED, feed_hash)
    with urlopen(Request(SITE + SETUP, method="HEAD"), timeout=20) as response:
        if (response.headers.get("ETag", "").strip('"').lower() != exe_hash or
                int(response.headers["Content-Length"]) != size):
            raise ValueError("官网首装包未同步")
    if f"github.com/{REPO}/releases/tag/build-{build}\"".encode() not in fetch(SITE):
        raise ValueError("下载页未同步")


def draft(tag, commit, files, body):
    # 同构建只允许补传缺失附件，不覆盖任何已有附件或标签。
    releases = api("releases?per_page=100")
    release = next((r for r in releases if r["tag_name"] == tag), None)
    tags = api("git/matching-refs/tags/" + tag)
    for ref in tags:
        if ref["ref"] == "refs/tags/" + tag and ref["object"]["sha"] != commit:
            raise ValueError("已有标签指向其他提交")
    if release is None:
        release = api("releases", "--method", "POST", "-f", "tag_name=" + tag, "-f",
                      "target_commitish=" + commit, "-f", "name=Sidera YGO · Build " + tag[6:],
                      "-f", "body=" + body, "-F", "draft=true")
    if release["target_commitish"] != commit or release["body"].replace("\r\n", "\n") != body or release["prerelease"]:
        raise ValueError("已有发行记录与本次内容不一致")
    path = "releases/" + str(release["id"])
    wanted = {p.name: "sha256:" + digest(p) for p in files}
    present = {a["name"]: a["digest"] for a in release["assets"]}
    if any(wanted.get(n) != h or h is None for n, h in present.items()):
        raise ValueError("同名附件不一致，保留原文件")
    missing = [str(p) for p in files if p.name not in present]
    if missing:
        if not release["draft"]:
            raise ValueError("已公开版本缺少附件")
        gh("release", "upload", tag, "-R", REPO, *missing)
    if {a["name"]: a["digest"] for a in api(path)["assets"]} != wanted:
        raise ValueError("GitHub 附件核对失败")
    return path, release["draft"]


def publish(root, build, commit):
    inputs = json.loads((root / "inputs.json").read_bytes())
    if (build < 14 or inputs["rehearsal"] is not False or inputs["sourceCommit"] != commit
            or inputs["build"] != build or not str(inputs["runId"]).isdigit()):
        raise ValueError("不是本次正式候选")
    previous = inputs["previousManifestSha256"].lower()
    verify_url(UPDATES + FEED, previous)
    assets = root / "assets"
    feed = assets / FEED
    payload = base64.b64decode(json.loads(feed.read_bytes())["manifest"], validate=True)
    manifest = json.loads(payload)
    if (payload != (root / "manifest.bin").read_bytes() or manifest["build"] != build
            or hashlib.sha256(payload).hexdigest() != inputs["manifestPayloadSha256"].lower()):
        raise ValueError("签名载荷与候选不符")
    exe = root / SETUP
    source = root / f"source-{build}.zip"
    exe_hash, feed_hash = digest(exe), digest(feed)
    if exe_hash != inputs["installerSha256"].lower() or digest(source) != inputs["sourceSha256"].lower():
        raise ValueError("源码或安装包与候选不符")
    version, tag = f"win-{build}", f"build-{build}"
    folder = assets / version
    verify_version(folder, manifest, feed_hash, exe_hash)
    files = [exe, feed, source, root / "inputs.json"]
    if build >= 15:
        if manifest.get("gitee") != gitee.PROJECT:
            raise ValueError("本版签名清单缺少正确的 Gitee 手动下载入口")
        gitee.verify_tag(build, commit)
        named = root / f"SideraYGO-Setup-Build-{build}.exe"
        if not named.exists():
            with named.open("xb") as output:
                output.write(exe.read_bytes())
        if digest(named) != exe_hash:
            raise ValueError("已有版本号附件与安装包不同")
        files.append(named)
    checksums = root / "SHA256SUMS.txt"
    checksums.write_bytes("".join(f"{digest(p)}  {p.name}\n" for p in files).encode())
    files.append(checksums)
    base = "https://github.com/" + REPO
    body = (f"Windows x64 · [官网]({SITE}) · [本版源码]({base}/tree/{commit}) · "
            f"[构建记录]({base}/actions/runs/{inputs['runId']})\n\n"
            f"{manifest['notes'].replace('• ', '- ')}\n\n"
            f"安装包 SHA-256 为 `{exe_hash}`。\n\n"
            f"```powershell\ngh attestation verify .\\{SETUP} -R {REPO} --source-digest {commit} "
            f"--signer-workflow {REPO}/.github/workflows/release.yml --deny-self-hosted-runners\n```")
    if build >= 15:
        body = f"Windows x64 · 下载 `{named.name}`。两个安装包内容相同，任选一个即可。\n\n" + body
    path, pending = draft(tag, commit, files, body)
    nonce = uuid.uuid4().hex
    remote = f"{REMOTE}/.stage-{build}-{nonce}"
    print("服务器清单备份", remote + "/previous.json", flush=True)

    def site(action):
        return subprocess.run(["ssh", "-o", "BatchMode=yes", "server", "python3", "-", action, str(build),
                               nonce, previous, feed_hash, exe_hash], check=True, stdout=subprocess.PIPE,
                              input=Path(__file__).with_name("release_site.py").read_bytes()).stdout.strip()

    def upload(paths, destination):
        subprocess.run(["scp", "-q", "-o", "BatchMode=yes", *paths, f"server:{remote}/{destination}"], check=True)

    mode = site("init")
    if mode not in (b"upload", b"reuse"):
        raise ValueError("网站暂存状态不明")
    jobs = [([feed], "")]
    if mode == b"upload":
        jobs.extend([
            ([folder / (c["name"] + ".zip") for c in manifest["components"]], version + "/"),
            ([folder / "installer" / n for n in (SETUP, "installer.json")], version + "/installer/"),
        ])
    parallel(upload, jobs)
    site("stage")
    parallel(verify_url, [(UPDATES + version + "/" + c["name"] + ".zip", c["sha256"].lower())
                          for c in manifest["components"]])
    if pending:
        api(path, "--method", "PATCH", "-F", "draft=false", "-f", "make_latest=true")
    if api("git/ref/tags/" + tag)["object"]["sha"] != commit:
        raise ValueError("公开标签与源码提交不同")
    installers = [SETUP, named.name] if build >= 15 else [SETUP]
    parallel(verify_url, [(f"{base}/releases/download/{tag}/{name}", exe_hash) for name in installers])
    if build >= 15:
        gitee.publish(build, commit, manifest["notes"], named, exe_hash)
    site("switch")
    try:
        for delay in (0, 5, 15):
            time.sleep(delay)
            try:
                verify_live(build, feed_hash, exe_hash, exe.stat().st_size)
                break
            except (OSError, ValueError):
                if delay == 15:
                    raise
    except Exception:
        site("rollback")
        verify_url(UPDATES + FEED, previous)
        raise
    print(f"{base}/releases/tag/{tag} · {SITE} · SHA-256 {exe_hash}")


if __name__ == "__main__":
    if sys.argv[1] == "--candidate":
        receive_candidate(Path(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5])
    else:
        publish(Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3])
