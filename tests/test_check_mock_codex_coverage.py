from __future__ import annotations

import contextlib
import io
import runpy
import sys
import unittest
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path
from unittest import mock


REPO_ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = REPO_ROOT / "scripts" / "check_mock_codex_coverage.py"


def load_module():
    loader = SourceFileLoader("check_mock_codex_coverage_module", str(MODULE_PATH))
    spec = spec_from_loader(loader.name, loader)
    assert spec is not None
    module = module_from_spec(spec)
    loader.exec_module(module)
    return module


class FakeResult:
    def __init__(self, ok: bool) -> None:
        self._ok = ok

    def wasSuccessful(self) -> bool:
        return self._ok


class FakeTraceRunner:
    def __init__(self, counts: dict[tuple[str, int], int], result_ok: bool) -> None:
        self._counts = counts
        self._result = FakeResult(result_ok)

    def runfunc(self, func, suite):  # noqa: ANN001
        return self._result

    def results(self):
        return type("Results", (), {"counts": self._counts})()


class CheckMockCodexCoverageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.module = load_module()

    def test_main_returns_one_when_tests_fail(self) -> None:
        stdout = io.StringIO()
        fake_runner = FakeTraceRunner({}, result_ok=False)

        with mock.patch.object(self.module.unittest, "TestLoader") as loader_cls, mock.patch.object(
            self.module.trace, "Trace", return_value=fake_runner
        ), contextlib.redirect_stdout(stdout):
            loader_cls.return_value.discover.return_value = object()
            exit_code = self.module.main()

        self.assertEqual(exit_code, 1)

    def test_main_returns_one_when_coverage_is_incomplete(self) -> None:
        stdout = io.StringIO()
        target = str(self.module.TARGET_FILE.resolve())
        fake_counts = {
            (target, 10): 1,
        }
        fake_runner = FakeTraceRunner(fake_counts, result_ok=True)

        with mock.patch.object(self.module.unittest, "TestLoader") as loader_cls, mock.patch.object(
            self.module.trace, "Trace", return_value=fake_runner
        ), mock.patch.object(self.module.trace, "_find_executable_linenos", return_value={10, 11}), contextlib.redirect_stdout(
            stdout
        ):
            loader_cls.return_value.discover.return_value = object()
            exit_code = self.module.main()

        self.assertEqual(exit_code, 1)
        self.assertIn("coverage: 1/2 lines (50.0%)", stdout.getvalue())
        self.assertIn("missing lines: 11", stdout.getvalue())

    def test_main_returns_zero_when_coverage_is_complete(self) -> None:
        stdout = io.StringIO()
        target = str(self.module.TARGET_FILE.resolve())
        fake_counts = {
            (target, 10): 1,
            (target, 11): 1,
            (str(REPO_ROOT / "tests" / "test_mock_codex_unit.py"), 99): 1,
        }
        fake_runner = FakeTraceRunner(fake_counts, result_ok=True)

        with mock.patch.object(self.module.unittest, "TestLoader") as loader_cls, mock.patch.object(
            self.module.trace, "Trace", return_value=fake_runner
        ), mock.patch.object(self.module.trace, "_find_executable_linenos", return_value={0, 10, 11}), contextlib.redirect_stdout(
            stdout
        ):
            loader_cls.return_value.discover.return_value = object()
            exit_code = self.module.main()

        self.assertEqual(exit_code, 0)
        self.assertIn("coverage: 2/2 lines (100.0%)", stdout.getvalue())

    def test_run_as_main_exits_zero(self) -> None:
        fake_runner = FakeTraceRunner({}, result_ok=False)
        with mock.patch("unittest.TestLoader") as loader_cls, mock.patch("trace.Trace", return_value=fake_runner):
            loader_cls.return_value.discover.return_value = object()
            with self.assertRaises(SystemExit) as context:
                runpy.run_path(str(MODULE_PATH), run_name="__main__")

        self.assertEqual(context.exception.code, 1)


if __name__ == "__main__":
    unittest.main()
