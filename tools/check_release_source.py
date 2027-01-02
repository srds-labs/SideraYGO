"""Compare a publication with its actual predecessor, before signing (Python 3.10+)."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
# Stable automation IDs, not translated labels. These are also embedded by Qt.
REQUIRED = """showPileCounts handMemory autoRps showKnownArt showImpermanenceColumns
pauseOnEmptySummon tabFocusTarget chatNoticeLines targetFocus targetCorner- soundVolume
installedNotesButton videoWithChat clipStart clipEnd importDeckFile copyDeckLink""".split()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_archive(data):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        names = [p for p in z.namelist() if not p.endswith("/")]
        if not names or len(names) != len(set(names)):
            raise ValueError("empty or ambiguous source archive")
        return {p: z.read(p).replace(b"\r\n", b"\n") for p in names}


def markers(tree):
    result = set()
    for path, data in tree.items():
        if not path.startswith(("client-qt/", "tests/")):
            continue
        if path.endswith(".qml"):
            for name in re.findall(rb'\bobjectName\s*:\s*"(\w+)"', data):
                result.add("qml:" + name.decode())
        if "/tests/" in path or path.startswith("tests/"):
            if path.endswith((".cpp", ".qml", ".py")):
                for name in re.findall(rb'(?m)^\s*(?:void\s+|function\s+test_|def\s+test_)(\w+)\s*\(', data):
                    result.add(f"test:{path}:{name.decode()}")
    return result


def losses(previous, base, current):
    issues = markers(previous) - markers(current)
    for path in previous:
        if path not in current:
            issues.add("file:" + path)
        elif previous[path] != base.get(path) and previous[path] != current[path]:
            # An earlier release may have shipped a dirty tree. Do not assume its
            # Git base contains all of the published code, even for changed files.
            issues.add("overlay:" + path)
    return issues


def check_source_features(tree):
    """Detect obsolete required markers in the committed UI before tagging."""
    qml = b"\n".join(data for path, data in tree.items()
                     if path.startswith("client-qt/qml/") and path.endswith(".qml"))
    missing = [name for name in REQUIRED if name.encode() not in qml]
    if missing:
        raise ValueError("QML missing required features: " + ", ".join(missing))


def check_package(exe):
    missing = [name for name in REQUIRED if name.encode("utf-16-le") not in exe]
    if missing:
        raise ValueError("client missing required features: " + ", ".join(missing))


def previous_build(build):
    # Builds 20, 26 and 29 were never published. Only their successors skip them.
    return {21: 19, 27: 25, 30: 28}.get(build, build - 1)


def prepare(previous_dir, build, exe):
    inputs = json.loads((previous_dir / "inputs.json").read_text(encoding="utf-8-sig"))
    number = inputs["build"]
    expected = previous_build(build)
    if number != expected:
        raise ValueError(f"expected the preceding release (Build {expected})")
    raw = (previous_dir / f"source-{number}.zip").read_bytes()
    if digest(raw) != inputs["sourceSha256"].lower():
        raise ValueError("previous source archive checksum mismatch")
    previous = read_archive(raw)
    revision = inputs.get("sourceCommit") or inputs["commits"][-1]
    if not re.fullmatch("[a-f0-9]{40}", revision):
        raise ValueError("invalid previous source commit")
    base = read_archive(git("archive", "--format=zip", revision))
    if git("status", "--porcelain", "--untracked-files=all", "--ignore-submodules=none"):
        raise ValueError("commit or isolate pending changes before release")
    commit = git("rev-parse", "HEAD").decode().strip()
    snapshot = git("archive", "--format=zip", commit)
    current = read_archive(snapshot)
    changes = sorted(p for p in previous.keys() | current.keys() if previous.get(p) != current.get(p))
    issues = losses(previous, base, current)
    # An intentional removal must be explicit, versioned and specific to this diff.
    review = current.get(f"docs/release-notes/{build}.removals.txt", b"").decode().splitlines()
    accepted = {line.strip() for line in review if line.strip() and not line.startswith("#")}
    if issues != accepted:
        raise ValueError("unreviewed removals or stale exceptions:\n" + "\n".join(sorted(issues ^ accepted)))
    check_package(exe)
    modules = {}
    for line in git("ls-tree", "HEAD", "ocgcore", "script").decode().splitlines():
        _, kind, sha, name = line.split()
        if kind != "commit":
            raise ValueError(f"unexpected submodule: {name}")
        modules[name] = sha
    info = dict(build=build, sourceCommit=commit, sourceSha256=digest(snapshot),
                submodules=modules, clientSha256=digest(exe), previousSourceSha256=digest(raw),
                changedPaths=changes, reviewedRemovals=sorted(issues))
    return snapshot, info


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path)
    parser.add_argument("build", type=int)
    parser.add_argument("client", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    source, metadata = prepare(args.previous, args.build, args.client.read_bytes())
    args.output.mkdir(exist_ok=False)
    (args.output / f"source-{args.build}.zip").write_bytes(source)
    (args.output / "inputs.json").write_text(json.dumps(metadata, indent=2), encoding="utf-8")
    print(f"Source check OK: {len(metadata['changedPaths'])} paths changed; {metadata['sourceCommit']}")
