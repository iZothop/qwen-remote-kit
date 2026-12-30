#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
bash "./install.sh" "$@"
STATUS=$?
echo ""
if [[ $STATUS -ne 0 ]]; then
  echo "Установка завершилась с ошибкой (код $STATUS)."
fi
read -r -p "Нажмите Enter, чтобы закрыть окно..." _
exit $STATUS
