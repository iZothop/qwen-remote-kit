#!/usr/bin/env bash
set -euo pipefail

OS_NAME="$(uname -s)"
if [[ "$OS_NAME" == "Darwin" ]]; then
  DEFAULT_DIR="$HOME/Library/Application Support/QwenRemote"
else
  DEFAULT_DIR="$HOME/.local/share/QwenRemote"
fi

INSTALL_DIR="${QWEN_REMOTE_DIR:-$DEFAULT_DIR}"
for arg in "$@"; do
  case "$arg" in
    --install-dir=*) INSTALL_DIR="${arg#*=}" ;;
  esac
done

PID_FILE="$INSTALL_DIR/run/open-webui.pid"
if [[ -f "$PID_FILE" ]]; then
  PID="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
    echo "Останавливаю Qwen Remote (PID $PID)..."
    kill "$PID" 2>/dev/null || true
    for _ in $(seq 1 15); do
      if ! kill -0 "$PID" 2>/dev/null; then
        break
      fi
      sleep 1
    done
    if kill -0 "$PID" 2>/dev/null; then
      kill -9 "$PID" 2>/dev/null || true
    fi
    rm -f "$PID_FILE"
    echo "Остановлено."
    exit 0
  fi
  rm -f "$PID_FILE"
fi

echo "Qwen Remote не запущен."
