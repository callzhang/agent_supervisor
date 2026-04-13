#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

resolve_swift() {
  if command -v swift >/dev/null 2>&1; then
    command -v swift
    return 0
  fi

  if command -v xcrun >/dev/null 2>&1; then
    xcrun --find swift 2>/dev/null || true
    return 0
  fi

  return 0
}

echo "[1/4] mock_codex contract"
python3 "$ROOT_DIR/scripts/test_mock_codex_contract.py"

echo
echo "[2/4] mock_codex coverage"
python3 "$ROOT_DIR/scripts/check_mock_codex_coverage.py"

echo
echo "[3/4] swift toolchain"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "host OS: $(uname -s)"
  echo "This target is a macOS SwiftUI app; build validation requires a macOS host with Xcode or Swift toolchain."
  exit 0
fi

SWIFT_BIN="$(resolve_swift)"
if [[ -n "${SWIFT_BIN:-}" ]]; then
  "$SWIFT_BIN" --version
else
  echo "swift: not installed"
  echo "Install Xcode or the Swift toolchain to continue with build/runtime validation."
  exit 0
fi

echo
echo "[4/4] swift build"
cd "$ROOT_DIR"
"$SWIFT_BIN" build
