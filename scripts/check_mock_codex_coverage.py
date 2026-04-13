#!/usr/bin/env python3
from __future__ import annotations

import sys
import trace
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
TARGET_FILE = REPO_ROOT / "scripts" / "mock_codex"
TEST_FILE = REPO_ROOT / "tests" / "test_mock_codex_unit.py"


def main() -> int:
    loader = unittest.TestLoader()
    suite = loader.discover(str(REPO_ROOT / "tests"), pattern="test_mock_codex_unit.py")

    tracer = trace.Trace(count=True, trace=False)
    result = tracer.runfunc(unittest.TextTestRunner(stream=sys.stdout, verbosity=2).run, suite)
    if not result.wasSuccessful():
        return 1

    counts = tracer.results().counts
    executable = {lineno for lineno in trace._find_executable_linenos(str(TARGET_FILE)) if lineno > 0}
    executed = {
        lineno
        for (filename, lineno), count in counts.items()
        if Path(filename).resolve() == TARGET_FILE.resolve() and count > 0
    }

    missing = sorted(executable - executed)
    total = len(executable)
    covered = len(executable & executed)
    percent = 100.0 if total == 0 else (covered / total) * 100

    print()
    print(f"target: {TARGET_FILE.relative_to(REPO_ROOT)}")
    print(f"tests: {TEST_FILE.relative_to(REPO_ROOT)}")
    print(f"coverage: {covered}/{total} lines ({percent:.1f}%)")

    if missing:
        print("missing lines:", ", ".join(str(line) for line in missing))
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
