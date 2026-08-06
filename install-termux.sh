#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
umask 077

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

case "$(uname -m)" in
  aarch64|arm64) ;;
  *) echo "ERROR: Android ARM64 is required; detected $(uname -m)." >&2; exit 1 ;;
esac
case "${PREFIX:-}" in
  /data/data/com.termux/*) ;;
  *) echo "ERROR: run this script inside the official Termux app." >&2; exit 1 ;;
esac
if [ "$(id -u)" -eq 0 ]; then
  echo "ERROR: do not run as root." >&2
  exit 1
fi

pkg update -y
pkg upgrade -y
pkg install -y git curl python python-pip nodejs-lts npm build-essential python-cryptography libffi openssl

if [ ! -x "$ROOT_DIR/python/.venv-termux/bin/python" ]; then
  python -m venv --system-site-packages "$ROOT_DIR/python/.venv-termux"
fi
PYTHON_BIN="$ROOT_DIR/python/.venv-termux/bin/python"
"$PYTHON_BIN" -m pip install --requirement "$ROOT_DIR/python/vacuum_bridge/requirements-termux.txt"
"$PYTHON_BIN" -m pip install --no-deps "python-miio==0.5.12"

npm --prefix "$ROOT_DIR/termux" ci --omit=dev

if [ ! -f "$ROOT_DIR/.env" ]; then
  cp "$ROOT_DIR/termux/.env.example" "$ROOT_DIR/.env"
  chmod 600 "$ROOT_DIR/.env"
  echo "Created $ROOT_DIR/.env; fill XIAOMI_VACUUM_IP and XIAOMI_VACUUM_TOKEN."
fi

PYTHONPATH="$ROOT_DIR/python" "$PYTHON_BIN" -c "from miio import MiotDevice; from vacuum_bridge.termux_config import load_termux_config; print('python-miio import: OK')"
PYTHONPATH="$ROOT_DIR/python" "$PYTHON_BIN" -m unittest discover -s "$ROOT_DIR/python/tests" -p "test_termux_*.py"
npm --prefix "$ROOT_DIR/termux" test

echo "Installation completed. Edit .env, then run ./local-test-termux.sh status."
