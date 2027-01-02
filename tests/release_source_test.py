import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from tools import check_release_source as check


def archive(files):
    raw = io.BytesIO()
    with zipfile.ZipFile(raw, "w") as output:
        for name, data in files.items():
            output.writestr(name, data)
    return raw.getvalue()


class ReleaseSourceTest(unittest.TestCase):
    def test_lost_overlay_and_missing_feature_tests(self):
        base = {"client-qt/qml/Main.qml": b"interval: 120"}
        shipped = {"client-qt/qml/Main.qml": b'interval: 50\nobjectName: "showKnownArt"',
                   "client-qt/src/chain_candidates.h": b"helper",
                   "client-qt/tests/x.qml": b"function test_columns() {}"}
        candidate = {**base, "client-qt/tests/x.qml": b""}
        self.assertEqual(check.losses(shipped, base, candidate), {
            "overlay:client-qt/qml/Main.qml", "file:client-qt/src/chain_candidates.h",
            "overlay:client-qt/tests/x.qml", "qml:showKnownArt", "test:client-qt/tests/x.qml:columns"})
        self.assertFalse(check.losses(shipped, base, shipped))

    def test_client_binary(self):
        names = " ".join(check.REQUIRED)
        check.check_package(names.encode("utf-16-le"))
        with self.assertRaisesRegex(ValueError, "showKnownArt"):
            check.check_package(names.replace("showKnownArt", "").encode("utf-16-le"))

    def test_target_corners_required_in_qml_and_binary(self):
        names = " ".join(check.REQUIRED)
        tree = {"client-qt/qml/CardTile.qml": names.encode()}
        check.check_source_features(tree)
        for marker in ("targetFocus", "targetCorner-"):
            with self.subTest(marker=marker):
                old = names.replace(marker, "flashingFace")
                with self.assertRaisesRegex(ValueError, marker):
                    check.check_package(old.encode("utf-16-le"))
                with self.assertRaisesRegex(ValueError, marker):
                    check.check_source_features({"client-qt/qml/CardTile.qml": old.encode(),
                                                 "client-qt/tests/qml/tst_client.qml": names.encode()})

    def test_only_build_21_skips_unreleased_20(self):
        self.check_predecessors(((20, 19), (21, 19), (22, 21)), (18, 19, 20, 21))

    def test_only_build_27_skips_unreleased_26(self):
        self.check_predecessors(((26, 25), (27, 25), (28, 27)), (19, 24, 25, 26, 27))

    def test_only_build_30_skips_unreleased_29(self):
        self.check_predecessors(((29, 28), (30, 28), (31, 30)), (25, 27, 28, 29, 30))

    def check_predecessors(self, builds, predecessors):
        exe = " ".join(check.REQUIRED).encode("utf-16-le")
        old = archive({"client-qt/main.qml": b"unchanged"})
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            for build, expected in builds:
                for previous in predecessors:
                    with self.subTest(build=build, previous=previous):
                        (path / "inputs.json").write_text(json.dumps({
                            "sourceCommit": "f" * 40, "build": previous, "sourceSha256": check.digest(old)}))
                        (path / f"source-{previous}.zip").write_bytes(old)
                        with patch.object(check, "git", side_effect=[old, b"", b"f" * 40, old, b""]):
                            if previous != expected:
                                with self.assertRaisesRegex(ValueError, "preceding"):
                                    check.prepare(path, build, exe)
                                continue
                            _, inputs = check.prepare(path, build, exe)
                        self.assertEqual(inputs["previousSourceSha256"], check.digest(old))

    def test_preflight(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            old = archive({"client-qt/main.qml": 'objectName: "first"'})
            (path / "source-12.zip").write_bytes(old)
            (path / "inputs.json").write_text(json.dumps({
                "sourceCommit": "f" * 40, "build": 12, "sourceSha256": check.digest(old)}))
            exe = " ".join(check.REQUIRED).encode("utf-16-le")
            with self.assertRaisesRegex(ValueError, "preceding"):
                check.prepare(path, 14, exe)
            current = {"client-qt/main.qml": 'objectName: "second"'}
            with patch.object(check, "git", side_effect=[old, b"dirty"]):
                with self.assertRaisesRegex(ValueError, "pending changes"):
                    check.prepare(path, 13, exe)
            with patch.object(check, "git", side_effect=[old, b"", b"f" * 40, archive(current)]):
                with self.assertRaisesRegex(ValueError, "qml:first"):
                    check.prepare(path, 13, exe)
            current["docs/release-notes/13.removals.txt"] = "qml:first"
            with patch.object(check, "git", side_effect=[old, b"", b"f" * 40, archive(current), b""]):
                snap, inputs = check.prepare(path, 13, exe)
                self.assertEqual(inputs["reviewedRemovals"], ["qml:first"])
                self.assertEqual(check.digest(snap), inputs["sourceSha256"])
            (path / "source-12.zip").write_bytes(old + b"x")
            with self.assertRaisesRegex(ValueError, "checksum"):
                check.prepare(path, 13, exe)
