"""
title: Git (Qwen Remote)
author: iZothop
version: 1.0.0
description: Git status, diff, log и commit для репозиториев на этом компьютере.
"""
import json
import os
import subprocess
from pathlib import Path


def _run_git(repo_path: str, args):
    p = Path(repo_path).expanduser().resolve()
    if not p.is_dir():
        return {"error": f"Directory not found: {p}"}
    try:
        proc = subprocess.run(
            ["git", "-C", str(p)] + args,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=30,
        )
        return {
            "exit_code": proc.returncode,
            "stdout": proc.stdout[:10000],
            "stderr": proc.stderr[:4000],
        }
    except FileNotFoundError:
        return {"error": "git is not installed on this computer"}
    except Exception as e:
        return {"error": str(e)}


class Tools:
    def git_status(self, repo_path: str) -> str:
        """Показать git status -sb в указанной папке репозитория."""
        return json.dumps(_run_git(repo_path, ["status", "-sb"]), ensure_ascii=False)

    def git_diff(self, repo_path: str, staged: bool = False) -> str:
        """Показать git diff (или git diff --cached при staged=True)."""
        args = ["diff", "--cached"] if staged else ["diff"]
        return json.dumps(_run_git(repo_path, args), ensure_ascii=False)

    def git_log(self, repo_path: str, count: int = 10) -> str:
        """Показать последние коммиты (git log --oneline)."""
        n = max(1, min(int(count), 50))
        return json.dumps(_run_git(repo_path, ["log", f"-n{n}", "--oneline", "--decorate"]), ensure_ascii=False)

    def git_commit(self, repo_path: str, message: str, add_all: bool = False) -> str:
        """Сделать локальный коммит (при add_all=True сначала выполняет git add -A)."""
        if not message or not message.strip():
            return json.dumps({"error": "Commit message is required"}, ensure_ascii=False)
        if add_all:
            add_res = _run_git(repo_path, ["add", "-A"])
            if add_res.get("exit_code", 1) != 0:
                return json.dumps(add_res, ensure_ascii=False)
        return json.dumps(_run_git(repo_path, ["commit", "-m", message.strip()]), ensure_ascii=False)
