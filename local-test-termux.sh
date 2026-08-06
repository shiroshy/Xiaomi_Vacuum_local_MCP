#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
umask 077

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COMMAND="${1:-}"
shift || true
case "$COMMAND" in status|locate|start|pause|stop|dock) ;; *) echo "Usage: ./local-test-termux.sh <status|locate|start|pause|stop|dock> [--allow-movement]" >&2; exit 2 ;; esac
case "$(uname -m)" in aarch64|arm64) ;; *) echo "ERROR: Android ARM64 is required." >&2; exit 1 ;; esac
if [ ! -x "$ROOT_DIR/python/.venv-termux/bin/python" ]; then echo "ERROR: run ./install-termux.sh first." >&2; exit 1; fi

export XIAOMI_VACUUM_PYTHON="$ROOT_DIR/python/.venv-termux/bin/python"
node "$ROOT_DIR/termux/local-control.mjs" "$COMMAND" "$@"
