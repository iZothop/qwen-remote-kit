#!/usr/bin/env bash
set -euo pipefail

OS_NAME="$(uname -s)"
if [[ "$OS_NAME" == "Darwin" ]]; then
  DEFAULT_DIR="$HOME/Library/Application Support/QwenRemote"
else
  DEFAULT_DIR="$HOME/.local/share/QwenRemote"
fi
INSTALL_DIR="${QWEN_REMOTE_DIR:-$DEFAULT_DIR}"

echo "Удаление Qwen Remote из: $INSTALL_DIR"

if [[ -x "$INSTALL_DIR/scripts/stop-qwen.sh" ]]; then
  QWEN_REMOTE_DIR="$INSTALL_DIR" "$INSTALL_DIR/scripts/stop-qwen.sh" || true
fi

if [[ "$OS_NAME" == "Darwin" ]]; then
  PLIST="$HOME/Library/LaunchAgents/ru.izothop.qwen-remote.plist"
  if [[ -f "$PLIST" ]]; then
    launchctl unload "$PLIST" >/dev/null 2>&1 || true
    rm -f "$PLIST"
    echo "Автозапуск LaunchAgent удалён."
  fi
  rm -f "$HOME/Desktop/Qwen — запустить.command" "$HOME/Desktop/Qwen — остановить.command"
  echo "Ярлыки с Рабочего стола удалены."
fi

read -r -p "Удалить также историю чатов и настройки ($INSTALL_DIR)? [y/N]: " ans
if [[ "$ans" =~ ^[YyДд]$ ]]; then
  rm -rf "$INSTALL_DIR"
  echo "Папка $INSTALL_DIR полностью удалена."
else
  rm -rf "$INSTALL_DIR/venv" "$INSTALL_DIR/scripts" "$INSTALL_DIR/tools" "$INSTALL_DIR/run"
  echo "Программа удалена; история чатов и конфиги сохранены в $INSTALL_DIR."
fi
