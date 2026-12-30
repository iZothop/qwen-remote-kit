#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
bash "./uninstall.sh" "$@"
echo ""
read -r -p "Нажмите Enter, чтобы закрыть окно..." _
