"""Guard the manual release workflow and its independent validation branches."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
PWSH = shutil.which("pwsh")


class ReleasePipelineTest(unittest.TestCase):
    @unittest.skipUnless(PWSH, "Requires PowerShell 7")
    def test_parallel_workers_propagate_failures(self):
        check = subprocess.run(
            [PWSH, "-NoProfile", "-NonInteractive", "-File", "tests/release_pipeline_test.ps1"],
            cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
        self.assertEqual(check.returncode, 0, check.stdout)
        for result in (b"PASS pass", b"PASS candidate", b"PASS updates", b"PASS regression",
                       b"PASS all", b"diagnostic-37", b"diagnostic-42"):
            self.assertIn(result, check.stdout)

    @unittest.skipUnless(PWSH, "Requires PowerShell 7")
    def test_old_local_data_never_activates(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            fixture = root / "old"
            (fixture / "script").mkdir(parents=True)
            (fixture / "cards.cdb").write_bytes(b"placeholder")
            scripts = root / "tools/windows"
            scripts.mkdir(parents=True)
            script = scripts / "release-preflight.ps1"
            shutil.copyfile(ROOT / "tools/windows" / script.name, script)
            run = subprocess.run([PWSH, "-NoProfile", "-NonInteractive", "-File", str(script),
                                  "-FixtureSource", str(fixture)], cwd=root, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, timeout=30)
            self.assertNotEqual(run.returncode, 0)
            self.assertIn(b"c91488070.lua", run.stdout)
            self.assertFalse((root / "build/release-data").exists())
            self.assertEqual((fixture / "cards.cdb").read_bytes(), b"placeholder")

    def test_manual_gate_and_artifacts(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")
        self.assertIn("on:\n  workflow_dispatch:", workflow)
        self.assertNotIn("  push:", workflow)
        self.assertIn("default: true", workflow)
        self.assertIn("persist-credentials: false", workflow)
        self.assertEqual(workflow.count("GH_TOKEN:"), 1)
        positions = [workflow.index(item) for item in (
            "GH_TOKEN:", "-DownloadOnly", "-PrepareRelease", "unittest discover",
            "-Focus $env:HOTFIX_TESTS", "actions/attest@", "if: ${{ !inputs.rehearsal }}",
            "name: candidate", "if: inputs.rehearsal", "name: rehearsal")]
        self.assertEqual(positions, sorted(positions))
        self.assertNotIn("continue-on-error", workflow[positions[4]:])
        for path in ("candidate.zip", "candidate/manifest.bin", "candidate/inputs.json",
                     "candidate/SideraYGO-Setup.exe"):
            self.assertIn("build/" + path, workflow[positions[5]:positions[6]])
        self.assertNotIn("publish-release.ps1", workflow)
