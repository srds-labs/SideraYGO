"""只用隔离目录、合成候选和命令替身，禁止连接真实发行服务。"""
import hashlib
import io
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from tools import sync_release as sync


class CandidateTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.commit = "a" * 40
        self.started = "2026-12-30T01:02:03+00:00"
        self.inner = b"attest this candidate"
        self.artifact = dict(name="candidate", expired=False, id=12, created_at="2026-12-30T01:03:00Z",
                             workflow_run=dict(id=7, head_sha=self.commit))
        self.wrap()
        self.metadata = self.enterContext(patch.object(sync, "api", return_value=dict(
            total_count=1, artifacts=[self.artifact])))
        self.get = self.enterContext(patch.object(sync.subprocess, "run", side_effect=self.download))
        self.enterContext(patch("builtins.print"))

    def wrap(self, name="candidate.zip"):
        stream = io.BytesIO()
        with zipfile.ZipFile(stream, "w") as archive:
            archive.writestr(name, self.inner)
        self.raw = stream.getvalue()
        self.artifact["size_in_bytes"] = len(self.raw)
        self.artifact["digest"] = "sha256:" + hashlib.sha256(self.raw).hexdigest()

    def download(self, args, **kwargs):
        self.assertEqual(args, ["gh", "api", f"repos/{sync.REPO}/actions/artifacts/{self.artifact['id']}/zip"])
        self.assertTrue(kwargs["check"])
        kwargs["stdout"].write(self.raw)

    def receive(self, run=7):
        target = Path(tempfile.mkdtemp(dir=self.root))
        sync.receive_candidate(target, run, self.commit, self.started)
        self.assertEqual((target / "candidate.zip").read_bytes(), self.inner)

    def test_reuse_still_queries_github_and_separates_run_and_artifact(self):
        self.receive()
        self.receive()
        self.assertEqual(self.get.call_count, 1)
        self.assertEqual(self.metadata.call_count, 2)
        self.metadata.assert_called_with("actions/runs/7/artifacts?name=candidate")
        self.artifact["workflow_run"]["id"] = 8
        self.receive(8)
        self.artifact["id"] = 13
        self.receive(8)
        self.assertEqual(self.get.call_count, 3)

    def test_corrupt_cache_blocked(self):
        self.receive()
        next((self.root / "candidate-cache").glob("*.zip")).write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError, "摘要"):
            self.receive()

    def test_wrong_run_commit_attempt_expiration_and_ambiguous_lookup(self):
        self.receive()
        for change in [dict(expired=True), dict(workflow_run=dict(id=6)),
                       dict(workflow_run=dict(id=7, head_sha="b" * 40)),
                       dict(created_at="2026-12-29T01:03:00Z")]:
            with patch.dict(self.artifact, change), self.assertRaises(ValueError):
                self.receive()
        self.metadata.return_value["total_count"] = 2
        with self.assertRaises(ValueError):
            self.receive()
        self.assertEqual(self.get.call_count, 1)

    def test_bad_download_never_enters_cache(self):
        self.raw = b"truncated"
        with self.assertRaisesRegex(ValueError, "摘要"):
            self.receive()
        self.wrap("../candidate.zip")
        with self.assertRaisesRegex(ValueError, "内容"):
            self.receive()
        self.get.side_effect = OSError("network")
        with self.assertRaises(OSError):
            self.receive()
        self.assertEqual(list((self.root / "candidate-cache").iterdir()), [])

    def test_segment_order_length_and_no_range_fallback(self):
        self.inner = b"test" * (5 * 1024 * 1024)
        self.wrap()

        def fetch(args, **kwargs):
            start, end = map(int, args[-1].removeprefix("Range: bytes=").split("-"))
            kwargs["stdout"].write(self.raw[start:end + 1])

        self.get.side_effect = fetch
        self.receive()
        self.assertEqual(self.get.call_count, 3)
        self.get.reset_mock()
        self.get.side_effect = lambda args, **kw: kw["stdout"].write(self.raw)
        self.artifact["id"] += 1
        self.receive()
        self.assertEqual(self.get.call_count, 1)
        self.artifact["id"] += 1
        self.get.side_effect = lambda args, **kw: kw["stdout"].write(b"short")
        with self.assertRaisesRegex(ValueError, "分段"):
            self.receive()


class PrepareOnlyTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("pwsh"), "需要 PowerShell 7.2+")
    def test_offline_publish_entry(self):
        env = {k: v for k, v in os.environ.items() if k not in ("GITEE_TOKEN", "GH_TOKEN", "GITHUB_TOKEN")}
        command = ["pwsh", "-NoProfile", "-NonInteractive", "-File", str(Path(__file__).with_suffix(".ps1"))]
        result = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
        self.assertEqual(result.returncode, 0, result.stdout.decode("utf-8", errors="replace"))
