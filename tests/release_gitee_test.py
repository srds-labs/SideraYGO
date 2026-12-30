"""模拟 Gitee 发行记录和下载，测试不使用网络或已配置的授权。"""
import io
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

from tools import gitee_release as mirror


class MirrorTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.commit = "a" * 40
        self.root = Path(tmp.name)
        self.content = b"verified"
        self.prepare(14)
        self.rest = "\r\n\r\n【记录】\r\n- 保留原文\r\n" + self.sha.upper()
        self.record = dict(id=7, assets=[dict(name=mirror.SETUP)], body=mirror.OLD_LINE + self.rest)
        self.tag = self.enterContext(patch.object(mirror, "verify_tag"))
        self.read = self.enterContext(patch.object(mirror, "release", side_effect=lambda *_: self.record.copy()))
        self.get = self.enterContext(patch.object(mirror, "verify_download"))
        self.post = self.enterContext(patch.object(mirror, "write", side_effect=self.write))
        self.enterContext(patch.object(mirror.time, "sleep"))
        self.enterContext(patch("builtins.print"))

    def prepare(self, build):
        self.build = build
        self.exe = self.root / f"SideraYGO-Setup-Build-{build}.exe"
        self.exe.write_bytes(self.content)
        self.sha = mirror.digest(self.exe)

    def write(self, path, **kwargs):
        if path == "/7/attach_files":
            self.assertEqual(kwargs["file"], (self.exe.name, self.content))
            self.record["assets"].append(dict(name=self.exe.name))
        elif not path:
            self.record = dict(id=7, assets=[], **kwargs["fields"])
        else:
            self.assertEqual((path, kwargs["method"]), ("/7", "PATCH"))
            self.assertEqual(self.get.call_args.args, (14, self.exe.name, self.sha))
            self.record.update(kwargs["fields"])

    def publish(self, **options):
        mirror.publish(self.build, self.commit, "• 测试", self.exe, self.sha, **options)

    def test_backfill_only_once_and_preserve_notes(self):
        self.publish(dry_run=True)
        self.post.assert_not_called()
        self.publish()
        self.assertEqual([item["name"] for item in self.record["assets"]], [mirror.SETUP, self.exe.name])
        self.assertEqual(self.record["body"], f"Windows x64 · 下载 {self.exe.name}。"
                         f"两个安装包内容相同，任选一个即可。{mirror.INSTALL}" + self.rest)
        self.publish()
        self.assertEqual(self.post.call_count, 2)

    def test_wrong_original_or_changed_header_stops(self):
        self.get.side_effect = ValueError("wrong")
        with self.assertRaisesRegex(ValueError, "wrong"):
            self.publish()
        self.get.side_effect = None
        self.record["body"] = "其他说明" + self.rest
        with self.assertRaises(ValueError):
            self.publish()
        self.post.assert_not_called()

    def test_resumes_after_download_failure(self):
        self.get.side_effect = [None, ValueError("wrong")]
        with self.assertRaisesRegex(ValueError, "wrong"):
            self.publish()
        self.assertEqual(self.record["body"], mirror.OLD_LINE + self.rest)
        self.get.side_effect = None
        self.publish()
        self.assertEqual(self.post.call_count, 2)

    def test_new_release(self):
        self.prepare(15)
        self.read.side_effect = lambda *_: self.record.copy() if self.record else None
        self.record = None
        self.publish()
        self.assertEqual(self.record["target_commitish"], self.commit)
        self.assertIn("- 测试", self.record["body"])
        self.assertEqual(self.record["assets"], [dict(name=self.exe.name)])
        self.publish()
        self.assertEqual(self.post.call_count, 2)
        self.exe.write_bytes(b"changed")
        with self.assertRaises(ValueError):
            self.publish()
        self.assertEqual(self.post.call_count, 2)

    def new_release(self):
        self.prepare(15)
        self.record = None
        self.read.side_effect = lambda *_: self.record.copy() if self.record else None

    def test_lost_success_responses_do_not_duplicate_post(self):
        self.new_release()

        def lost_response(*args, **kwargs):
            self.write(*args, **kwargs)
            raise mirror.InterruptedWrite()

        self.post.side_effect = lost_response
        self.publish()
        self.assertEqual(self.post.call_count, 2)
        self.get.assert_called_once_with(15, self.exe.name, self.sha)
        self.assertEqual(self.tag.call_count, 4)

    def test_only_retry_confirmed_missing(self):
        self.new_release()
        self.get.side_effect = [HTTPError("test", 404, "", {}, None), None]

        def interrupted(path, **kwargs):
            if self.post.call_count in (1, 3):
                raise mirror.InterruptedWrite()
            self.write(path, **kwargs)

        self.post.side_effect = interrupted
        self.publish()
        self.assertEqual(self.post.call_count, 4)
        self.assertEqual(self.post.call_args_list[0], self.post.call_args_list[1])
        self.assertEqual(self.post.call_args_list[2], self.post.call_args_list[3])
        self.assertEqual(len(self.record["assets"]), 1)
        self.assertEqual(self.get.call_count, 2)

    def test_ambiguous_attachment_stops(self):
        self.new_release()
        self.publish()
        self.record["assets"] = []
        self.post.side_effect = mirror.InterruptedWrite()
        self.post.reset_mock()
        with self.assertRaisesRegex(ValueError, "尚未列出"):
            self.publish()
        self.post.assert_not_called()
        for result in (None, ValueError("wrong"), HTTPError("test", 403, "", {}, None)):
            self.post.reset_mock()
            self.get.side_effect = [HTTPError("test", 404, "", {}, None), result]
            with self.assertRaises((ValueError, HTTPError)):
                self.publish()
            self.assertEqual(self.post.call_count, 1)
        self.post.reset_mock()
        self.get.side_effect = HTTPError("test", 404, "", {}, None)
        with self.assertRaises(mirror.InterruptedWrite):
            self.publish()
        self.assertEqual(self.post.call_count, 2)

    def test_changed_release_or_tag_stops_retry(self):
        self.new_release()
        self.publish()
        self.record["assets"] = []
        self.post.reset_mock()
        self.post.side_effect = mirror.InterruptedWrite()
        self.get.side_effect = HTTPError("test", 404, "", {}, None)
        self.tag.side_effect = [None, ValueError("wrong tag")]
        with self.assertRaisesRegex(ValueError, "wrong tag"):
            self.publish()
        self.assertEqual(self.post.call_count, 1)
        self.post.reset_mock()
        self.tag.side_effect = None
        self.read.side_effect = [self.record, {**self.record, "body": "changed"}]
        with self.assertRaises(ValueError):
            self.publish()
        self.assertEqual(self.post.call_count, 1)

    def test_existing_same_name_never_overwrites_on_digest_mismatch(self):
        self.new_release()
        self.publish()
        self.post.reset_mock()
        self.get.side_effect = ValueError("wrong")
        with self.assertRaisesRegex(ValueError, "wrong"):
            self.publish()
        self.record["assets"].append(dict(name=self.exe.name))
        with self.assertRaisesRegex(ValueError, "多个同名"):
            self.publish()
        self.post.assert_not_called()

    def test_repeated_create_failure_is_bounded(self):
        self.new_release()
        self.post.side_effect = mirror.InterruptedWrite()
        with self.assertRaises(mirror.InterruptedWrite):
            self.publish()
        self.assertEqual(self.post.call_count, 2)


class TransportTests(unittest.TestCase):
    def test_only_retry_transient_errors(self):
        with patch.dict(os.environ, {"GITEE_TOKEN": "test-only"}), patch.object(mirror, "build_opener") as opener:
            for status, retry in [(401, False), (422, False), (429, False), (503, True)]:
                opener.return_value.open.side_effect = HTTPError("test", status, "", {}, None)
                with self.assertRaises(RuntimeError) as caught:
                    mirror.write("", fields={})
                self.assertEqual(isinstance(caught.exception, mirror.InterruptedWrite), retry)
                self.assertNotIn("test-only", str(caught.exception))
    def test_tag_without_release_returns_json_null(self):
        with patch.object(mirror, "urlopen", return_value=io.BytesIO(b"null")):
            self.assertIsNone(mirror.release(15, "a" * 40))

    def test_annotated_tag(self):
        with patch.object(mirror.subprocess, "check_output",
                          return_value="wrong\trefs/tags/build-14\nright\trefs/tags/build-14^{}\n"):
            mirror.verify_tag(14, "right")
            with self.assertRaises(ValueError):
                mirror.verify_tag(14, "wrong")

    def test_upload_requires_token_and_never_puts_it_in_url(self):
        with patch.dict(os.environ, {"GITEE_TOKEN": ""}), patch.object(mirror, "build_opener") as opener:
            with self.assertRaisesRegex(ValueError, "GITEE_TOKEN"):
                mirror.write("", fields={})
            opener.assert_not_called()
            os.environ["GITEE_TOKEN"] = "test-only"
            mirror.write("/7/attach_files", file=("test.exe", b"abc"))
            request = opener.return_value.open.call_args.args[0]
            self.assertEqual(request.full_url, mirror.API + "/7/attach_files")
            self.assertIn(b'name="access_token"\r\n\r\ntest-only', request.data)
            self.assertIn(b'name="file"; filename="test.exe"', request.data)
            self.assertIn(b"\r\n\r\nabc\r\n", request.data)
            self.assertIsInstance(opener.call_args.args[0], mirror.NoRedirect)
