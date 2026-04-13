from __future__ import annotations

import subprocess
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
BUILD_SCRIPT = REPO_ROOT / "scripts" / "build_codex_supervisor_mac.sh"
DEV_CHECK_SCRIPT = REPO_ROOT / "scripts" / "dev_check_codex_supervisor_mac.sh"


class MacOSShellScriptTests(unittest.TestCase):
    def test_build_script_rejects_non_darwin_hosts(self) -> None:
        result = subprocess.run([str(BUILD_SCRIPT)], capture_output=True, text=True, check=False)

        self.assertEqual(result.returncode, 1)
        self.assertIn("host OS: Linux", result.stdout)
        self.assertIn("must be built on macOS", result.stdout)

    def test_build_script_rejects_invalid_configuration_before_os_specific_work(self) -> None:
        result = subprocess.run([str(BUILD_SCRIPT), "invalid"], capture_output=True, text=True, check=False)

        self.assertEqual(result.returncode, 1)
        self.assertIn("host OS: Linux", result.stdout)

    def test_dev_check_runs_mock_gates_before_host_guard(self) -> None:
        result = subprocess.run([str(DEV_CHECK_SCRIPT)], capture_output=True, text=True, check=False)

        self.assertEqual(result.returncode, 0)
        self.assertIn("[1/4] mock_codex contract", result.stdout)
        self.assertIn("[2/4] mock_codex coverage", result.stdout)
        self.assertIn("coverage: 93/93 lines (100.0%)", result.stdout)
        self.assertIn("[3/4] swift toolchain", result.stdout)
        self.assertIn("host OS: Linux", result.stdout)


if __name__ == "__main__":
    unittest.main()
