"""Guard the manual release workflow and its independent validation branches."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from package_regressions import check_package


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
                       b"PASS python", b"PASS all", b"diagnostic-37", b"diagnostic-42", b"diagnostic-43"):
            self.assertIn(result, check.stdout)

    def test_package_is_required_and_must_be_current(self):
        with tempfile.TemporaryDirectory() as temp:
            runtime = Path(temp)
            version = "f" * 32
            with self.assertRaises(FileNotFoundError):
                check_package(runtime, version)
            (runtime / "current.txt").write_text(version)
            with self.assertRaises(FileNotFoundError):
                check_package(runtime, version)
            program = runtime / "versions" / version
            program.mkdir(parents=True)
            for name in ("SideraYGO.exe", "SideraEngine.exe"):
                (program / name).touch()
            with self.assertRaises(RuntimeError):
                check_package(runtime, "e" * 32)
            check_package(runtime, version)

    def test_skipped_mcp_fails_even_when_unittest_reports_ok(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            runtime = root / "build/sideraygo-portable"
            version = "e" * 32
            program = runtime / "versions" / version
            program.mkdir(parents=True)
            (runtime / "current.txt").write_text(version)
            for name in ("SideraYGO.exe", "SideraEngine.exe"):
                (program / name).touch()
            tests = root / "tests"
            tests.mkdir()
            (tests / "mcp_test.py").write_text(
                "import unittest\nclass Fixture(unittest.TestCase):\n"
                + "".join(f"    def test_pass_{n}(self): pass\n" for n in range(8))
                + "    def test_skipped(self): self.skipTest('no package')\n")
            run = subprocess.run([sys.executable, "-B", str(ROOT / "tests/package_regressions.py"), version],
                                 cwd=root, capture_output=True, timeout=30)
            self.assertNotEqual(run.returncode, 0)
            self.assertIn(b"MCP passed 8/9", run.stderr)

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
            "GH_TOKEN:", "-DownloadOnly", "-PrepareRelease", "./tools/windows/ci-package.ps1 -BuildNumber",
            "-Focus $env:HOTFIX_TESTS", "actions/attest@", "if: ${{ !inputs.rehearsal }}",
            "name: candidate", "if: inputs.rehearsal", "name: rehearsal")]
        self.assertEqual(positions, sorted(positions))
        self.assertNotIn("continue-on-error", workflow[positions[4]:])
        for path in ("candidate.zip", "candidate/manifest.bin", "candidate/inputs.json",
                     "candidate/SideraYGO-Setup.exe"):
            self.assertIn("build/" + path, workflow[positions[5]:positions[6]])
        self.assertNotIn("publish-release.ps1", workflow)
        self.assertNotIn("unittest discover", workflow)
        build = (ROOT / "client-qt/build.ps1").read_text(encoding="utf-8")
        worker = "New-SideraWorker './tests/package_regressions.py' @($packageVersion)"
        self.assertEqual(build.count(worker), 1)
        self.assertLess(build.index("publish-runtime.ps1"), build.index(worker))
        self.assertLess(build.index(worker), build.index("Invoke-SideraParallel $ValidationWorkers"))
        self.assertNotIn("if ($Focus)", build[build.index("publish-runtime.ps1"):build.index(worker)])
