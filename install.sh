#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"

DEFAULT_URL="https://izothop.tail431081.ts.net/qwen-api/v1"
DEFAULT_MODEL="qwen38-27b-abliterated"
OPEN_WEBUI_VERSION="0.13.0"

if [[ "$OS_NAME" == "Darwin" ]]; then
  INSTALL_DIR="$HOME/Library/Application Support/QwenRemote"
else
  INSTALL_DIR="$HOME/.local/share/QwenRemote"
fi

SERVER_URL=""
API_KEY=""
API_KEY_FILE=""
WORKSPACE_INPUT=""
PORT="3000"
AUTOSTART="ask"
CREATE_DESKTOP=1
OPEN_BROWSER=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --server-url) SERVER_URL="$2"; shift 2 ;;
    --api-key-file) API_KEY_FILE="$2"; shift 2 ;;
    --workspace) WORKSPACE_INPUT="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --autostart) AUTOSTART="yes"; shift ;;
    --no-autostart) AUTOSTART="no"; shift ;;
    --no-desktop) CREATE_DESKTOP=0; shift ;;
    --no-open) OPEN_BROWSER=0; shift ;;
    *) echo "Неизвестный параметр: $1" >&2; exit 2 ;;
  esac
done

echo "============================================================"
echo "  Установка Qwen Remote (Open WebUI + локальные инструменты)"
echo "  Платформа: $OS_NAME ($ARCH_NAME)"
echo "  Папка установки: $INSTALL_DIR"
echo "============================================================"
echo ""

# 1. Server URL
if [[ -z "$SERVER_URL" ]]; then
  read -r -p "Адрес сервера модели [$DEFAULT_URL]: " SERVER_URL
  SERVER_URL="${SERVER_URL:-$DEFAULT_URL}"
fi
SERVER_URL="${SERVER_URL%/}"

# 2. API key (masked prompt or file)
if [[ -n "$API_KEY_FILE" ]]; then
  if [[ ! -f "$API_KEY_FILE" ]]; then
    echo "Ошибка: файл с ключом не найден: $API_KEY_FILE" >&2
    exit 1
  fi
  API_KEY="$(tr -d '\r\n' < "$API_KEY_FILE")"
fi
if [[ -z "$API_KEY" ]]; then
  echo "Введите API-ключ доступа к iZothop (ввод скрыт, можно вставить через Cmd+V):"
  read -r -s -p "API-ключ: " API_KEY
  echo ""
  API_KEY="$(printf '%s' "$API_KEY" | tr -d '\r\n')"
fi
if [[ ${#API_KEY} -lt 16 ]]; then
  echo "Ошибка: API-ключ слишком короткий или пустой." >&2
  exit 1
fi

# 3. Workspace folders
DEFAULT_WS=""
if [[ -d "$HOME/Projects" ]]; then
  DEFAULT_WS="$HOME/Projects"
else
  DEFAULT_WS="$HOME/Documents"
fi
if [[ -z "$WORKSPACE_INPUT" ]]; then
  read -r -p "Рабочая папка для файлов/кода (несколько через ':') [$DEFAULT_WS]: " WORKSPACE_INPUT
  WORKSPACE_INPUT="${WORKSPACE_INPUT:-$DEFAULT_WS}"
fi

# 4. Autostart question on macOS
if [[ "$AUTOSTART" == "ask" ]]; then
  if [[ "$OS_NAME" == "Darwin" ]]; then
    read -r -p "Запускать Open WebUI автоматически при входе в macOS? [y/N]: " ans
    if [[ "$ans" =~ ^[YyДд]$ ]]; then
      AUTOSTART="yes"
    else
      AUTOSTART="no"
    fi
  else
    AUTOSTART="no"
  fi
fi

# 5. Ensure uv is installed (per-user, no Homebrew, no sudo!)
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
if ! command -v uv >/dev/null 2>&1; then
  echo ""
  echo "[1/5] Устанавливаю uv (менеджер Python в папку пользователя, без sudo и Homebrew)..."
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
fi
UV_BIN="$(command -v uv)"
echo "[1/5] uv найден: $UV_BIN"

# 6. Install managed Python 3.11 & create venv
echo "[2/5] Готовлю Python 3.11 и виртуальное окружение..."
mkdir -p "$INSTALL_DIR/config" "$INSTALL_DIR/data" "$INSTALL_DIR/logs" "$INSTALL_DIR/run" "$INSTALL_DIR/scripts" "$INSTALL_DIR/tools"
"$UV_BIN" python install 3.11
if [[ ! -x "$INSTALL_DIR/venv/bin/python" ]]; then
  "$UV_BIN" venv --python 3.11 "$INSTALL_DIR/venv"
fi

# 7. Install Open WebUI + pypdf
echo "[3/5] Устанавливаю Open WebUI $OPEN_WEBUI_VERSION (при первой установке займёт 2–5 минут)..."
"$UV_BIN" pip install --python "$INSTALL_DIR/venv/bin/python" "open-webui==$OPEN_WEBUI_VERSION" "pypdf"

# 8. Copy scripts and tools
cp -f "$SCRIPT_DIR/scripts/start-qwen.sh" "$INSTALL_DIR/scripts/start-qwen.sh"
cp -f "$SCRIPT_DIR/scripts/stop-qwen.sh" "$INSTALL_DIR/scripts/stop-qwen.sh"
cp -f "$SCRIPT_DIR/scripts/configure-webui.py" "$INSTALL_DIR/scripts/configure-webui.py"
chmod +x "$INSTALL_DIR/scripts/start-qwen.sh" "$INSTALL_DIR/scripts/stop-qwen.sh"
cp -f "$SCRIPT_DIR"/tools/*.py "$INSTALL_DIR/tools/"

# 9. Write settings.json and secrets.json (chmod 600)
"$INSTALL_DIR/venv/bin/python" - "$INSTALL_DIR/config/settings.json" "$INSTALL_DIR/config/secrets.json" "$SERVER_URL" "$PORT" "$DEFAULT_MODEL" "$WORKSPACE_INPUT" <<PYEOF
import json, os, pathlib, sys
cfg_p, sec_p, url, port, model, ws_raw = sys.argv[1:7]
roots = []
for part in ws_raw.split(":"):
    part = part.strip()
    if part:
        roots.append(str(pathlib.Path(part).expanduser().resolve()))
if not roots:
    roots = [str((pathlib.Path.home() / "Documents").resolve())]
pathlib.Path(cfg_p).write_text(json.dumps({
    "server_url": url,
    "port": int(port),
    "default_model": model,
    "workspace_roots": roots,
}, ensure_ascii=False, indent=2), encoding="utf-8")
PYEOF

# Write API key without passing it in process argv
QWEN_TMP_KEY="$API_KEY" "$INSTALL_DIR/venv/bin/python" - "$INSTALL_DIR/config/secrets.json" <<'PYEOF'
import json, os, pathlib, sys
sec_p = pathlib.Path(sys.argv[1])
sec_p.write_text(json.dumps({"api_key": os.environ["QWEN_TMP_KEY"]}, ensure_ascii=False, indent=2), encoding="utf-8")
os.chmod(sec_p, 0o600)
PYEOF
unset API_KEY

# 10. Start Open WebUI and configure tools + default model
echo "[4/5] Запускаю Open WebUI и подключаю инструменты..."
QWEN_REMOTE_DIR="$INSTALL_DIR" "$INSTALL_DIR/scripts/start-qwen.sh" --no-browser

"$INSTALL_DIR/venv/bin/python" "$INSTALL_DIR/scripts/configure-webui.py"   --base-url "http://127.0.0.1:$PORT"   --tools-dir "$INSTALL_DIR/tools"   --model-id "$DEFAULT_MODEL"

# 11. Desktop shortcuts & optional launchd autostart on macOS
echo "[5/5] Создаю ярлыки..."
if [[ "$OS_NAME" == "Darwin" && "$CREATE_DESKTOP" -eq 1 && -d "$HOME/Desktop" ]]; then
  START_CMD="$HOME/Desktop/Qwen — запустить.command"
  STOP_CMD="$HOME/Desktop/Qwen — остановить.command"
  cat > "$START_CMD" <<EOF
#!/usr/bin/env bash
exec "$INSTALL_DIR/scripts/start-qwen.sh"
EOF
  cat > "$STOP_CMD" <<EOF
#!/usr/bin/env bash
exec "$INSTALL_DIR/scripts/stop-qwen.sh"
EOF
  chmod +x "$START_CMD" "$STOP_CMD"
  echo "  Ярлыки на Рабочем столе созданы."
fi

if [[ "$OS_NAME" == "Darwin" && "$AUTOSTART" == "yes" ]]; then
  PLIST="$HOME/Library/LaunchAgents/ru.izothop.qwen-remote.plist"
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>ru.izothop.qwen-remote</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$INSTALL_DIR/scripts/start-qwen.sh</string>
    <string>--no-browser</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$INSTALL_DIR/logs/launchd.out.log</string>
  <key>StandardErrorPath</key>
  <string>$INSTALL_DIR/logs/launchd.err.log</string>
</dict>
</plist>
EOF
  launchctl unload "$PLIST" >/dev/null 2>&1 || true
  launchctl load -w "$PLIST" >/dev/null 2>&1 || true
  echo "  Автозапуск macOS (LaunchAgent) включён."
fi

echo ""
echo "============================================================"
echo "  Установка завершена!"
echo "  Чат открыт на: http://127.0.0.1:$PORT"
echo "  Настройки:     $INSTALL_DIR/config/settings.json"
echo "============================================================"
if [[ "$OS_NAME" == "Darwin" && "$OPEN_BROWSER" -eq 1 ]]; then
  open "http://127.0.0.1:$PORT"
fi
