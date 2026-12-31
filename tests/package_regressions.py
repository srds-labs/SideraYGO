"""Windows 打包后执行 unittest 全发现，缺包、错包或跳过 MCP 都阻断交付。"""
from pathlib import Path
import re
import sys
import unittest


def check_package(package, expected):
    version = (package / "current.txt").read_text(encoding="utf-8-sig").strip()
    if not re.fullmatch("[0-9a-f]{32}", version) or version != expected:
        raise RuntimeError("MCP package version mismatch")
    for name in ("SideraYGO.exe", "SideraEngine.exe"):
        if not (package / "versions" / version / name).is_file():
            raise FileNotFoundError(name)


class PackageResult(unittest.TextTestResult):
    mcp_passes = 0

    def addSuccess(self, test):
        super().addSuccess(test)
        if test.id().startswith("mcp_test."):
            self.mcp_passes += 1


if __name__ == "__main__":
    sys.path.insert(0, str(Path.cwd()))
    package = Path("build/sideraygo-portable")
    expected = sys.argv[1] if len(sys.argv) > 1 else (package / "current.txt").read_text().strip()
    check_package(package, expected)
    loader = unittest.defaultTestLoader
    suite = loader.discover("tests", pattern="*_test.py")
    required = loader.loadTestsFromName("mcp_test").countTestCases()
    result = unittest.TextTestRunner(resultclass=PackageResult, verbosity=2).run(suite)
    check_package(package, expected)
    if not result.wasSuccessful() or required < 8 or result.mcp_passes != required:
        sys.exit(f"Package regression failed. MCP passed {result.mcp_passes}/{required}")
    print(f"PASS MCP {result.mcp_passes}/{required} on {expected}")
