"""
title: PDF и ZIP архивы (Qwen Remote)
author: iZothop
version: 1.0.0
description: Чтение текста PDF и просмотр/чтение файлов внутри ZIP-архивов.
"""
import json
import os
import zipfile
from pathlib import Path


def _check_path(path_str: str) -> Path:
    cfg = os.environ.get("QWEN_REMOTE_CONFIG", "")
    roots = []
    if cfg and os.path.isfile(cfg):
        try:
            roots = [Path(r).expanduser().resolve() for r in (json.loads(Path(cfg).read_text(encoding="utf-8-sig")).get("workspace_roots") or [])]
        except Exception:
            roots = []
    if not roots:
        roots = [(Path.home() / "Documents").resolve()]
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
    raise PermissionError(f"Path outside allowed folders: {rp}")


class Tools:
    def read_pdf(self, path: str, max_pages: int = 10, max_chars: int = 12000) -> str:
        """Извлечь текст из PDF-файла (до max_pages страниц)."""
        try:
            from pypdf import PdfReader
        except ImportError:
            return json.dumps({"error": "pypdf is not installed in venv"}, ensure_ascii=False)
        try:
            fp = _check_path(path)
            reader = PdfReader(str(fp))
            total = len(reader.pages)
            limit = max(1, min(int(max_pages), 30))
            parts = []
            for i in range(min(total, limit)):
                parts.append(f"--- Page {i + 1} ---\n" + (reader.pages[i].extract_text() or ""))
            text = "\n".join(parts)
            return json.dumps({
                "path": str(fp),
                "total_pages": total,
                "read_pages": min(total, limit),
                "truncated": len(text) > max_chars,
                "text": text[:max_chars],
            }, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)

    def list_zip(self, path: str, max_entries: int = 100) -> str:
        """Показать список файлов внутри ZIP-архива."""
        try:
            fp = _check_path(path)
            with zipfile.ZipFile(fp, "r") as zf:
                infos = zf.infolist()[: max(1, min(int(max_entries), 300))]
                items = [{"name": i.filename, "bytes": i.file_size} for i in infos]
                return json.dumps({"path": str(fp), "total": len(zf.infolist()), "items": items}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)

    def read_zip_entry(self, path: str, member: str, max_chars: int = 10000) -> str:
        """Прочитать текстовый файл внутри ZIP-архива."""
        try:
            fp = _check_path(path)
            with zipfile.ZipFile(fp, "r") as zf:
                raw = zf.read(member)
                text = raw.decode("utf-8", errors="replace")
                return json.dumps({"path": str(fp), "member": member, "truncated": len(text) > max_chars, "content": text[:max_chars]}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)
