#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.cargo/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLUTTER_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_ROOT="$(cd "$FLUTTER_DIR/.." && pwd)"

CORE_ROOT="$("${APP_ROOT}/scripts/ensure_core.sh")"
echo "Using IronWarden Core at $CORE_ROOT"

cd "$CORE_ROOT"
cargo build --release -p iw_ffi

OS="$(uname -s)"
case "$OS" in
  Linux)
    echo "Built $CORE_ROOT/target/release/libironwarden_ffi.so"
    ;;
  Darwin)
    echo "Built $CORE_ROOT/target/release/libironwarden_ffi.dylib"
    ;;
  *)
    echo "Built release iw_ffi library under $CORE_ROOT/target/release/"
    ;;
esac
