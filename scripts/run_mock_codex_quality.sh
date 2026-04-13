#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "[1/3] python test suite"
python3 -m unittest discover -s "$ROOT_DIR/tests" -p 'test_*.py'

echo
echo "[2/3] mock_codex 100% coverage gate"
python3 "$ROOT_DIR/scripts/check_mock_codex_coverage.py"

echo
echo "[3/3] supervisor dev check"
"$ROOT_DIR/scripts/dev_check_codex_supervisor_mac.sh"
