"""
title: REA CLI (Optional, Qwen Remote)
author: iZothop
version: 1.0.0
description: Необязательный запуск локальной утилиты rea (Reverse Engineer Anything). Требует установленного REA.
"""
import json
import shutil
import subprocess


class Tools:
    def rea_version(self) -> str:
        """Проверить, установлена ли утилита rea на этом компьютере."""
        exe = shutil.which("rea")
        if not exe:
            return json.dumps({"error": "Utility 'rea' is not installed on this PC"}, ensure_ascii=False)
        try:
            p = subprocess.run([exe, "--version"], capture_output=True, text=True, timeout=15)
            return json.dumps({"exe": exe, "exit_code": p.returncode, "output": (p.stdout or p.stderr)[:1000]}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)
