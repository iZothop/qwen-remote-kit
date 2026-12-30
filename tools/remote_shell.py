"""
title: Терминал (zsh/bash/Python) — Qwen Remote
author: iZothop
version: 1.0.0
description: Запуск команд zsh/bash или скриптов Python на этом компьютере с таймаутом.
"""
import json
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path
from pydantic import BaseModel, Field


def _default_cwd():
    cfg = os.environ.get("QWEN_REMOTE_CONFIG", "")
    if cfg and os.path.isfile(cfg):
        try:
            roots = json.loads(Path(cfg).read_text(encoding="utf-8-sig")).get("workspace_roots") or []
            if roots:
                return str(Path(roots[0]).expanduser().resolve())
        except Exception:
            pass
    for candidate in (Path.home() / "Projects", Path.home() / "Documents"):
        if candidate.is_dir():
            return str(candidate)
    return str(Path.home())


class Tools:
    class Valves(BaseModel):
        max_timeout_sec: int = Field(default=60, description="Максимальный таймаут команды (секунд).")
        max_output_chars: int = Field(default=8000, description="Лимит вывода stdout/stderr.")

    def __init__(self):
        self.valves = self.Valves()

    def run_command(self, command: str, shell_type: str = "auto", cwd: str = "", timeout_sec: int = 30) -> str:
        """Выполнить команду в терминале ('auto'/'zsh'/'bash'/'python') локально на этом компьютере."""
        try:
            work_dir = os.path.expanduser(cwd.strip()) if cwd and cwd.strip() else _default_cwd()
            if not os.path.isdir(work_dir):
                return json.dumps({"error": f"Working directory not found: {work_dir}"}, ensure_ascii=False)
            t = max(1, min(int(timeout_sec), self.valves.max_timeout_sec))
            st = (shell_type or "auto").strip().lower()
            sys_name = platform.system()
            if st == "python":
                args = [sys.executable, "-c", command]
            elif st == "bash":
                args = [shutil.which("bash") or "/bin/bash", "-lc", command]
            elif st == "zsh":
                args = [shutil.which("zsh") or "/bin/zsh", "-lc", command]
            elif st == "powershell" or (st == "auto" and sys_name == "Windows"):
                args = ["powershell.exe", "-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", command]
            elif sys_name == "Darwin":
                args = [shutil.which("zsh") or "/bin/zsh", "-lc", command]
            else:
                args = [shutil.which("bash") or "/bin/bash", "-lc", command]
            proc = subprocess.run(
                args,
                cwd=work_dir,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=t,
            )
            cap = self.valves.max_output_chars
            return json.dumps({
                "exit_code": proc.returncode,
                "cwd": work_dir,
                "stdout": proc.stdout[:cap],
                "stderr": proc.stderr[:cap],
                "truncated": len(proc.stdout) > cap or len(proc.stderr) > cap,
            }, ensure_ascii=False)
        except subprocess.TimeoutExpired:
            return json.dumps({"error": f"Command timed out after {timeout_sec}s"}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)
