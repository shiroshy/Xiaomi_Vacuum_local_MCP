#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
umask 077

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
case "$(uname -m)" in aarch64|arm64) ;; *) echo "ERROR: Android ARM64 is required." >&2; exit 1 ;; esac
case "${PREFIX:-}" in /data/data/com.termux/*) ;; *) echo "ERROR: run inside Termux." >&2; exit 1 ;; esac
if [ "$(id -u)" -eq 0 ]; then echo "ERROR: do not run as root." >&2; exit 1; fi
if [ ! -f "$ROOT_DIR/.env" ]; then echo "ERROR: .env is missing; run ./install-termux.sh and fill it." >&2; exit 1; fi
if [ ! -x "$ROOT_DIR/python/.venv-termux/bin/python" ]; then echo "ERROR: Termux virtual environment is missing; run ./install-termux.sh." >&2; exit 1; fi
if [ ! -d "$ROOT_DIR/termux/node_modules" ]; then echo "ERROR: Node dependencies are missing; run ./install-termux.sh." >&2; exit 1; fi

chmod 600 "$ROOT_DIR/.env"
mkdir -p "$ROOT_DIR/logs"
chmod 700 "$ROOT_DIR/logs"
export XIAOMI_VACUUM_PYTHON="$ROOT_DIR/python/.venv-termux/bin/python"
MCP_PORT="${XIAOMI_MCP_PORT:-5050}"

if command -v termux-wake-lock >/dev/null 2>&1; then termux-wake-lock || true; fi
node "$ROOT_DIR/termux/server.mjs" >>"$ROOT_DIR/logs/termux-console.log" 2>&1 &
SERVER_PID=$!

cleanup() {
  trap - INT TERM HUP EXIT
  if kill -0 "$SERVER_PID" 2>/dev/null; then
    kill -TERM "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  if command -v termux-wake-unlock >/dev/null 2>&1; then termux-wake-unlock || true; fi
}
trap cleanup INT TERM HUP EXIT

READY=0
for _ in $(seq 1 30); do
  if curl --fail --silent "http://127.0.0.1:$MCP_PORT/healthz" >/dev/null; then
    echo "MCP server: http://127.0.0.1:$MCP_PORT/mcp"
    echo "Log: $ROOT_DIR/logs/termux-mcp.log"
    READY=1
    break
  fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "ERROR: MCP server stopped during startup. See logs/termux-console.log." >&2
    exit 1
  fi
  sleep 1
done
if [ "$READY" -ne 1 ]; then
  echo "ERROR: MCP server health check timed out. See logs/termux-console.log." >&2
  exit 1
fi

set +e
wait "$SERVER_PID"
EXIT_CODE=$?
set -e
exit "$EXIT_CODE"
