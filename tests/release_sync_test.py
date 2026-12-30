"""用临时网站目录和模拟的 GitHub API 验证发布顺序。"""
import base64
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools import release_site as site
from tools import sync_release as sync


class SyncTests(unittest.TestCase):
    def setUp(self):
        self.prepare(14)

    def prepare(self, build):
        self.build = build
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.host = self.root / "server"
        self.host.mkdir()
        self.current = self.host / site.FEED
        self.current.write_bytes(b"previous")
        self.previous = site.digest(self.current)
        self.commit = "a" * 40
        self.folder = self.root / f"assets/win-{self.build}"
        self.folder.mkdir(parents=True)
        self.exe = self.root / site.SETUP
        self.exe.write_bytes(b"installer")
        self.source = self.root / f"source-{self.build}.zip"
        self.source.write_bytes(b"source")
        parts = []
        for name in sorted(site.COMPONENTS):
            part = self.folder / (name + ".zip")
            part.write_bytes(name.encode())
            parts.append(dict(name=name, size=len(name), sha256=site.digest(part)))
        manifest = dict(format="SideraYGO-win-x64-1", build=self.build, notes="• 测试", components=parts)
        if self.build >= 15:
            manifest["gitee"] = sync.gitee.PROJECT
        payload = self.root / "manifest.bin"
        payload.write_bytes(json.dumps(manifest).encode())
        self.feed = self.root / "assets" / site.FEED
        self.feed.write_text(json.dumps(dict(manifest=base64.b64encode(payload.read_bytes()).decode())))
        self.info = dict(build=self.build, rehearsal=False, runId="1", sourceCommit=self.commit,
                         previousManifestSha256=self.previous, installerSha256=site.digest(self.exe),
                         sourceSha256=site.digest(self.source), manifestPayloadSha256=site.digest(payload))
        self.inputs = self.root / "inputs.json"
        self.inputs.write_text(json.dumps(self.info))
        folder = self.folder / "installer"
        folder.mkdir()
        shutil.copy(self.exe, folder)
        (folder / "installer.json").write_text(json.dumps(dict(
            build=self.build, size=self.exe.stat().st_size, manifestSha256=site.digest(self.feed),
            sha256=site.digest(self.exe))))
        self.events = []
        self.uploads = []
        self.public = False

    def remote(self, args, **kwargs):
        if args[0] == "ssh":
            action, build, *values = args[-6:]
            self.events.append(action)
            if action == "switch":
                self.assertTrue(self.public)
            result = site.apply(self.host, action, int(build), *values)
            return subprocess.CompletedProcess(args, 0, stdout=(result or "").encode())
        else:
            self.assertEqual(args[0], "scp")
            dest = self.host / args[-1].split("server:/srv/sidera-updates/")[1]
            for path in args[4:-1]:
                self.uploads.append(path.name)
                shutil.copyfile(path, dest / path.name)

    def api(self, path, *args):
        if path == "releases/7":
            self.public = True
            self.events.append("publish")
            return {}
        self.assertEqual(path, f"git/ref/tags/build-{self.build}")
        return dict(object=dict(sha=self.commit))

    def fetch(self, url):
        if url.startswith(sync.UPDATES):
            return (self.host / url[len(sync.UPDATES):]).read_bytes()
        self.assertTrue(self.public)
        return self.exe.read_bytes()

    def run_sync(self, fail=False):
        def live(*args):
            self.assertEqual(site.digest(self.current), site.digest(self.feed))
            if fail:
                raise ValueError("bad HEAD")
        with (patch.object(sync.subprocess, "run", self.remote),
              patch.object(sync, "draft", return_value=("releases/7", True)),
              patch.object(sync, "api", self.api), patch.object(sync, "fetch", self.fetch),
              patch.object(sync, "verify_live", live), patch.object(sync.time, "sleep"),
              patch("builtins.print")):
            sync.publish(self.root, self.build, self.commit)

    def test_order(self):
        self.run_sync()
        self.assertEqual(self.events, ["init", "stage", "publish", "switch"])
        self.assertEqual(self.current.read_bytes(), self.feed.read_bytes())

    def test_rollback_and_retry(self):
        with self.assertRaisesRegex(ValueError, "bad HEAD"):
            self.run_sync(fail=True)
        self.assertEqual(self.events[-1], "rollback")
        self.assertEqual(self.current.read_bytes(), b"previous")
        self.assertEqual(len(self.uploads), 7)
        self.uploads.clear()
        self.run_sync()
        self.assertEqual(self.uploads, [site.FEED])

    def test_no_overwrite(self):
        other = self.host / "win-14"
        shutil.copytree(self.folder, other)
        (other / "client.zip").write_bytes(b"wrong!")
        with self.assertRaises(ValueError):
            self.run_sync()
        self.assertFalse(self.public)
        self.assertEqual((other / "client.zip").read_bytes(), b"wrong!")
        self.assertEqual(self.uploads, [site.FEED])
        self.assertEqual(site.digest(self.current), self.previous)

    def test_incomplete_upload_stops_before_publication(self):
        original = self.remote

        def fail(args, **kwargs):
            if args[0] == "scp" and self.exe.name in [p.name for p in args[4:-1]]:
                raise OSError("upload failed")
            return original(args, **kwargs)

        with patch.object(self, "remote", fail), self.assertRaisesRegex(OSError, "upload failed"):
            self.run_sync()
        self.assertEqual(self.events, ["init"])
        self.assertEqual(site.digest(self.current), self.previous)

    def test_parallel_download_checks_fail_closed(self):
        for fail, events in [("engine.zip", ["init", "stage"]),
                             ("SideraYGO-Setup-Build-15.exe", ["init", "stage", "publish"]),
                             (site.SETUP, ["init", "stage", "publish"])]:
            self.prepare(15)
            original = self.fetch
            with (self.subTest(fail=fail), patch.object(sync.gitee, "verify_tag"),
                  patch.object(sync.gitee, "publish") as mirror,
                  patch.object(self, "fetch", lambda url: b"bad" if url.endswith(fail) else original(url)),
                  self.assertRaises(ValueError)):
                self.run_sync()
            mirror.assert_not_called()
            self.assertEqual(self.events, events)
            self.assertEqual(site.digest(self.current), self.previous)

    def test_wrong_installer_or_rehearsal(self):
        self.inputs.write_text(json.dumps({**self.info, "rehearsal": True}))
        with self.assertRaises(ValueError):
            self.run_sync()
        self.inputs.write_text(json.dumps(self.info))
        self.exe.write_bytes(b"tampered")
        with self.assertRaises(ValueError):
            self.run_sync()
        self.assertFalse(self.events)

    def test_rollback_cannot_replace_newer_release(self):
        self.run_sync()
        self.current.write_bytes(b"next")
        stage = next(self.host.glob(".stage-14-*"))
        with self.assertRaises(ValueError):
            site.apply(self.host, "rollback", 14, stage.name[-32:], self.previous,
                       site.digest(self.feed), site.digest(self.exe))
        self.assertEqual(self.current.read_bytes(), b"next")

    def test_draft_rejects_different_asset(self):
        release = dict(tag_name="build-14", target_commitish=self.commit, draft=True,
                       body="notes", prerelease=False, id=7, assets=[dict(name=site.SETUP, digest="wrong")])
        with (patch.object(sync, "api", side_effect=[[release], []]),
              patch.object(sync, "gh") as cli, self.assertRaises(ValueError)):
            sync.draft("build-14", self.commit, [self.exe], "notes")
        cli.assert_not_called()

    def test_draft_upload_and_readback(self):
        release = dict(tag_name="build-14", target_commitish=self.commit, draft=True,
                       body="notes", prerelease=False, id=7, assets=[])
        asset = dict(name=site.SETUP, digest="sha256:" + site.digest(self.exe))
        with (patch.object(sync, "api", side_effect=[[], [], release, {"assets": [asset]}]),
              patch.object(sync, "gh") as cli):
            self.assertEqual(sync.draft("build-14", self.commit, [self.exe], "notes"), ("releases/7", True))
        cli.assert_called_once_with("release", "upload", "build-14", "-R", sync.REPO, str(self.exe))

    def test_changed_website_stops_before_draft(self):
        self.current.write_bytes(b"newer")
        with self.assertRaises(ValueError):
            self.run_sync()
        self.assertFalse(self.events)

    def test_corrupt_component_stops_before_draft(self):
        (self.folder / "runtime.zip").write_bytes(b"corrupt")
        with self.assertRaises(ValueError):
            self.run_sync()
        self.assertFalse(self.events)

    def test_mirror_required_before_switch(self):
        self.prepare(15)
        named = self.root / "SideraYGO-Setup-Build-15.exe"
        with (patch.object(sync.gitee, "verify_tag") as tag,
              patch.object(sync.gitee, "publish", side_effect=ValueError("bad mirror")) as mirror,
              self.assertRaisesRegex(ValueError, "bad mirror")):
            self.run_sync()
        tag.assert_called_once_with(15, self.commit)
        mirror.assert_called_once_with(15, self.commit, "• 测试", named, site.digest(self.exe))
        self.assertEqual(self.events, ["init", "stage", "publish"])
        self.assertEqual(self.current.read_bytes(), b"previous")
        self.assertEqual(named.read_bytes(), self.exe.read_bytes())
        checksums = (self.root / "SHA256SUMS.txt").read_text()
        for path in (named, self.exe):
            self.assertIn(f"{site.digest(path)}  {path.name}", checksums)

    def test_new_build_order_and_conflicting_copy(self):
        self.prepare(15)
        with (patch.object(sync.gitee, "verify_tag"),
              patch.object(sync.gitee, "publish", side_effect=lambda *args: self.events.append("gitee"))):
            self.run_sync()
        self.assertEqual(self.events, ["init", "stage", "publish", "gitee", "switch"])
        self.prepare(15)
        named = self.root / "SideraYGO-Setup-Build-15.exe"
        named.write_bytes(b"other")
        with patch.object(sync.gitee, "verify_tag"), self.assertRaises(ValueError):
            self.run_sync()
        self.assertEqual(named.read_bytes(), b"other")
        self.assertFalse(self.events)
