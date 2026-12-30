"""
title: Файлы компьютера (Qwen Remote)
author: iZothop
version: 1.0.0
description: Чтение, список, поиск и запись файлов в разрешённых папках этого компьютера.
"""
import json
import os
from pathlib import Path
from pydantic import BaseModel, Field


def _split_paths(raw_str: str):
    sep = ";" if ";" in raw_str else os.pathsep
    return [p.strip() for p in raw_str.split(sep) if p.strip()]


def _load_roots(override_str: str = ""):
    roots = []
    if override_str and override_str.strip():
        raw = _split_paths(override_str)
    else:
        cfg_path = os.environ.get("QWEN_REMOTE_CONFIG", "")
        raw = []
        if cfg_path and os.path.isfile(cfg_path):
            try:
                data = json.loads(Path(cfg_path).read_text(encoding="utf-8-sig"))
                raw = data.get("workspace_roots") or []
            except Exception:
                raw = []
        if not raw:
            proj = Path.home() / "Projects"
            docs = Path.home() / "Documents"
            raw = [str(p) for p in (proj, docs) if p.exists()] or [str(docs)]
    for item in raw:
        try:
            roots.append(Path(item).expanduser().resolve())
        except Exception:
            pass
    return roots


def _resolve_allowed(path_str: str, roots):
    if not roots:
        raise ValueError("No allowed workspace roots configured")
    if not path_str or path_str.strip() in (".", ""):
        return roots[0]
    p = Path(path_str).expanduser()
    if not p.is_absolute():
        p = roots[0] / p
    rp = p.resolve()
    for r in roots:
        try:
            rp.relative_to(r)
            return rp
        except ValueError:
            continue
    raise PermissionError(f"Path outside allowed folders: {rp}. Allowed: {[str(r) for r in roots]}")


class Tools:
    class Valves(BaseModel):
        allowed_roots: str = Field(
            default="",
            description="Разрешённые папки (через ':' на macOS/Linux или ';' на Windows; пусто = из настроек установщика)."
        )
        max_read_chars: int = Field(default=12000, description="Максимум символов при чтении файла.")
        max_write_bytes: int = Field(default=512000, description="Максимум байт при записи файла.")

    def __init__(self):
        self.valves = self.Valves()

    def list_files(self, path: str = "", pattern: str = "*", max_entries: int = 80) -> str:
        """Показать файлы и папки внутри разрешённого каталога."""
        try:
            roots = _load_roots(self.valves.allowed_roots)
            target = _resolve_allowed(path, roots)
            if not target.exists():
                return json.dumps({"error": f"Not found: {target}"}, ensure_ascii=False)
            if target.is_file():
                st = target.stat()
                return json.dumps({"path": str(target), "type": "file", "bytes": st.st_size}, ensure_ascii=False)
            items = []
            limit = max(1, min(int(max_entries), 200))
            for entry in sorted(target.glob(pattern or "*"))[:limit]:
                items.append({
                    "name": entry.name,
                    "type": "dir" if entry.is_dir() else "file",
                    "bytes": entry.stat().st_size if entry.is_file() else 0,
                })
            return json.dumps({"dir": str(target), "roots": [str(r) for r in roots], "items": items}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)

    def read_file(self, path: str, start_line: int = 1, max_lines: int = 200) -> str:
        """Прочитать текстовый файл построчно (с ограничением по объёму)."""
        try:
            roots = _load_roots(self.valves.allowed_roots)
            target = _resolve_allowed(path, roots)
            if not target.is_file():
                return json.dumps({"error": f"File not found: {target}"}, ensure_ascii=False)
            text = target.read_text(encoding="utf-8", errors="replace")
            lines = text.splitlines()
            s = max(1, int(start_line))
            cnt = max(1, min(int(max_lines), 400))
            chunk = "\n".join(lines[s - 1 : s - 1 + cnt])
            truncated = len(chunk) > self.valves.max_read_chars
            if truncated:
                chunk = chunk[: self.valves.max_read_chars]
            return json.dumps({
                "path": str(target),
                "total_lines": len(lines),
                "start_line": s,
                "truncated": truncated or (s - 1 + cnt < len(lines)),
                "content": chunk,
            }, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)

    def search_files(self, query: str, path: str = "", max_hits: int = 30) -> str:
        """Найти подстроку в текстовых файлах внутри разрешённой папки."""
        try:
            roots = _load_roots(self.valves.allowed_roots)
            target = _resolve_allowed(path, roots)
            q = (query or "").strip().lower()
            if not q:
                return json.dumps({"error": "Empty query"}, ensure_ascii=False)
            hits = []
            limit = max(1, min(int(max_hits), 60))
            skip_dirs = {".git", "node_modules", "venv", ".venv", "__pycache__", "dist", "build"}
            for root_dir, dirs, files in os.walk(target):
                dirs[:] = [d for d in dirs if d not in skip_dirs]
                for fn in files:
                    fp = Path(root_dir) / fn
                    try:
                        if fp.stat().st_size > 1_000_000:
                            continue
                        raw = fp.read_bytes()
                        if b"\x00" in raw[:2048]:
                            continue
                        for idx, ln in enumerate(raw.decode("utf-8", errors="replace").splitlines(), 1):
                            if q in ln.lower():
                                hits.append({"file": str(fp), "line": idx, "text": ln[:220]})
                                if len(hits) >= limit:
                                    return json.dumps({"query": query, "hits": hits, "truncated": True}, ensure_ascii=False)
                    except Exception:
                        continue
            return json.dumps({"query": query, "hits": hits, "truncated": False}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)

    def write_file(self, path: str, content: str, overwrite: bool = False) -> str:
        """Создать или перезаписать текстовый файл внутри разрешённой папки (overwrite=True для перезаписи)."""
        try:
            roots = _load_roots(self.valves.allowed_roots)
            target = _resolve_allowed(path, roots)
            data = (content or "").encode("utf-8")
            if len(data) > self.valves.max_write_bytes:
                return json.dumps({"error": f"Content exceeds limit ({self.valves.max_write_bytes} bytes)"}, ensure_ascii=False)
            if target.exists() and not overwrite:
                return json.dumps({"error": f"File already exists: {target}. Pass overwrite=True to replace."}, ensure_ascii=False)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
            return json.dumps({"written": str(target), "bytes": len(data)}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)
