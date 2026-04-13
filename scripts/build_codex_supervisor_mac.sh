#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_CONFIG="${1:-debug}"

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

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "host OS: $(uname -s)"
  echo "AgentSupervisorMac is a macOS SwiftUI app and must be built on macOS."
  exit 1
fi

SWIFT_BIN="$(resolve_swift)"
if [[ -z "${SWIFT_BIN:-}" ]]; then
  echo "swift: not installed"
  echo "Install Xcode or the Swift toolchain, then retry."
  exit 1
fi

case "$BUILD_CONFIG" in
  debug|release)
    ;;
  *)
    echo "usage: $0 [debug|release]"
    exit 2
    ;;
esac

echo "[1/2] swift version"
"$SWIFT_BIN" --version

echo
echo "[2/2] swift build ($BUILD_CONFIG)"
cd "$ROOT_DIR"
"$SWIFT_BIN" build -c "$BUILD_CONFIG"
