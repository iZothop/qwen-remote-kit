#!/usr/bin/env bash
set -euo pipefail

OS_NAME="$(uname -s)"
if [[ "$OS_NAME" == "Darwin" ]]; then
  DEFAULT_DIR="$HOME/Library/Application Support/QwenRemote"
else
  DEFAULT_DIR="$HOME/.local/share/QwenRemote"
fi

INSTALL_DIR="${QWEN_REMOTE_DIR:-$DEFAULT_DIR}"
NO_BROWSER=0
for arg in "$@"; do
  case "$arg" in
    --no-browser) NO_BROWSER=1 ;;
    --install-dir=*) INSTALL_DIR="${arg#*=}" ;;
  esac
done

CFG_FILE="$INSTALL_DIR/config/settings.json"
SEC_FILE="$INSTALL_DIR/config/secrets.json"
VENV_BIN="$INSTALL_DIR/venv/bin"
PID_FILE="$INSTALL_DIR/run/open-webui.pid"
LOG_DIR="$INSTALL_DIR/logs"

if [[ ! -f "$CFG_FILE" || ! -f "$SEC_FILE" ]]; then
  echo "Ошибка: QwenRemote не настроен в '$INSTALL_DIR'. Сначала запустите install.command (или install.sh)." >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR/run" "$LOG_DIR" "$INSTALL_DIR/data"

# Read settings cleanly via venv python (no jq dependency)
eval "$("$VENV_BIN/python" - "$CFG_FILE" "$SEC_FILE" <<'PYEOF'
import json, shlex, sys
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
sec = json.load(open(sys.argv[2], encoding="utf-8"))
print("SERVER_URL=" + shlex.quote(str(cfg.get("server_url", ""))))
print("PORT=" + shlex.quote(str(cfg.get("port", 3000))))
print("DEFAULT_MODEL=" + shlex.quote(str(cfg.get("default_model", "qwen38-27b-abliterated"))))
print("API_KEY=" + shlex.quote(str(sec.get("api_key", ""))))
PYEOF
)"

# Check if already running
if [[ -f "$PID_FILE" ]]; then
  OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [[ -n "$OLD_PID" ]] && kill -0 "$OLD_PID" 2>/dev/null; then
    echo "Qwen Remote уже запущен (PID $OLD_PID): http://127.0.0.1:$PORT"
    if [[ "$NO_BROWSER" -eq 0 && "$OS_NAME" == "Darwin" ]]; then
      open "http://127.0.0.1:$PORT"
    fi
    exit 0
  fi
fi

export DATA_DIR="$INSTALL_DIR/data"
export QWEN_REMOTE_CONFIG="$CFG_FILE"
export WEBUI_AUTH="false"
export ENABLE_OLLAMA_API="false"
export ENABLE_OPENAI_API="true"
export OPENAI_API_BASE_URL="$SERVER_URL"
export OPENAI_API_BASE_URLS="$SERVER_URL"
export OPENAI_API_KEY="$API_KEY"
export OPENAI_API_KEYS="$API_KEY"
export WEBUI_URL="http://127.0.0.1:$PORT"
export DEFAULT_MODELS="$DEFAULT_MODEL"
export DEFAULT_MODEL_PARAMS='{"function_calling":"native","chat_template_kwargs":{"enable_thinking":false}}'
export ENABLE_PERSISTENT_CONFIG="false"
export ENABLE_VERSION_UPDATE_CHECK="false"
export DO_NOT_TRACK="true"
export SCARF_NO_ANALYTICS="true"
export ANONYMIZED_TELEMETRY="false"

STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_LOG="$LOG_DIR/open-webui-$STAMP.log"

echo "Запускаю Open WebUI на http://127.0.0.1:$PORT ..."
nohup "$VENV_BIN/open-webui" serve --host 127.0.0.1 --port "$PORT" >"$OUT_LOG" 2>&1 &
NEW_PID=$!
echo "$NEW_PID" > "$PID_FILE"

READY=0
for _ in $(seq 1 90); do
  if ! kill -0 "$NEW_PID" 2>/dev/null; then
    echo "Ошибка: Open WebUI завершился при запуске. Лог: $OUT_LOG" >&2
    tail -n 30 "$OUT_LOG" >&2 || true
    exit 1
  fi
  if curl -fsS --max-time 2 "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 2
done

if [[ "$READY" -ne 1 ]]; then
  echo "Ошибка: Open WebUI не ответил за 180 сек. Лог: $OUT_LOG" >&2
  exit 1
fi

echo "Готово! Чат доступен по адресу: http://127.0.0.1:$PORT"
if [[ "$NO_BROWSER" -eq 0 && "$OS_NAME" == "Darwin" ]]; then
  open "http://127.0.0.1:$PORT"
fi
