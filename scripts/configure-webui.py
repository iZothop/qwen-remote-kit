"""Configure local Open WebUI: import tools, set default model qwen38-27b-abliterated and bind core tools."""
import argparse
import json
import pathlib
import sys
import urllib.error
import urllib.request


def api_call(base_url: str, path: str, body=None, token: str = None, timeout: int = 30):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(base_url.rstrip("/") + path, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return json.loads(raw) if raw.strip() else {}
    except urllib.error.HTTPError as e:
        detail = e.read(1500).decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {e.code} on {path}: {detail}") from None


def get_auth_token(base_url: str, email: str, password: str, name: str):
    # With WEBUI_AUTH=false, Open WebUI still issues a local admin token via /api/v1/auths/signin or allows anonymous admin.
    try:
        r = api_call(base_url, "/api/v1/auths/signin", {"email": email, "password": password})
        if r.get("token"):
            return r["token"]
    except Exception:
        pass
    try:
        r = api_call(base_url, "/api/v1/auths/signup", {"email": email, "password": password, "name": name})
        if r.get("token"):
            return r["token"]
    except Exception:
        pass
    # Try anonymous (WEBUI_AUTH=false)
    try:
        api_call(base_url, "/api/v1/tools/")
        return None
    except Exception as e:
        raise RuntimeError(f"Could not authenticate to local Open WebUI: {e}")


def upsert_tool(base_url: str, token: str, tool_id: str, name: str, description: str, content: str):
    payload = {
        "id": tool_id,
        "name": name,
        "content": content,
        "meta": {"description": description},
        "access_grants": [],
    }
    try:
        api_call(base_url, f"/api/v1/tools/id/{tool_id}", token=token)
        api_call(base_url, f"/api/v1/tools/id/{tool_id}/update", body=payload, token=token)
        return "updated"
    except RuntimeError as e:
        if "HTTP 404" in str(e) or "HTTP 401" in str(e) or "not found" in str(e).lower():
            api_call(base_url, "/api/v1/tools/create", body=payload, token=token)
            return "created"
        raise


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--base-url", default="http://127.0.0.1:3000")
    p.add_argument("--tools-dir", required=True)
    p.add_argument("--model-id", default="qwen38-27b-abliterated")
    p.add_argument("--email", default="admin@localhost")
    p.add_argument("--password", default="qwen-remote-local")
    args = p.parse_args()

    token = get_auth_token(args.base_url, args.email, args.password, "Qwen Remote User")
    tools_dir = pathlib.Path(args.tools_dir)

    tool_defs = [
        ("remote_calculator", "Калькулятор", "Точные арифметические и побитовые вычисления.", "remote_calculator.py", True),
        ("remote_files", "Файлы компьютера", "Список, чтение, поиск и запись файлов в разрешённых папках.", "remote_files.py", True),
        ("remote_shell", "PowerShell / Python", "Запуск команд PowerShell и скриптов Python с таймаутом.", "remote_shell.py", True),
        ("remote_git", "Git", "git status, diff, log и commit на этом компьютере.", "remote_git.py", True),
        ("remote_web_fetch", "Чтение URL", "Загрузка текста публичной веб-страницы по URL.", "remote_web_fetch.py", True),
        ("remote_docs", "PDF и ZIP", "Чтение PDF и просмотр/чтение ZIP-архивов.", "remote_docs.py", False),
    ]

    default_tool_ids = []
    for tid, name, desc, fname, enabled_by_default in tool_defs:
        fp = tools_dir / fname
        if not fp.is_file():
            print(f"SKIP missing tool file: {fp}")
            continue
        status = upsert_tool(args.base_url, token, tid, name, desc, fp.read_text(encoding="utf-8"))
        print(f"TOOL {tid}: {status} (default={enabled_by_default})")
        if enabled_by_default:
            default_tool_ids.append(tid)

    # Configure model entry in Open WebUI with bound default tools
    models = api_call(args.base_url, "/api/v1/models/all", token=token)
    existing = next((m for m in models if m.get("id") == args.model_id), None)
    system_prompt = (
        "Ты локальный ИИ-ассистент Qwen 27B. Модель работает на домашнем сервере iZothop, "
        "а все инструменты (файлы, команды, Git, PDF/ZIP) выполняются локально на компьютере пользователя. "
        "Для работы с файлами, кодом и вычислениями используй подключённые инструменты и не выдумывай их результаты."
    )
    model_payload = {
        "id": args.model_id,
        "base_model_id": None,
        "name": "Qwen 27B (iZothop)",
        "meta": {
            "description": "Удалённая модель Qwen 27B на iZothop + локальные инструменты этого ПК",
            "toolIds": default_tool_ids,
            "capabilities": {
                "vision": False,
                "usage": True,
                "citations": True,
            },
        },
        "params": {
            "function_calling": "native",
            "system": system_prompt,
        },
        "access_grants": [],
        "is_active": True,
    }
    if existing:
        # Preserve existing meta/params where appropriate, update toolIds
        meta = dict(existing.get("meta") or {})
        meta["toolIds"] = default_tool_ids
        params = dict(existing.get("params") or {})
        params.setdefault("function_calling", "native")
        params.setdefault("system", system_prompt)
        form = {
            "id": existing["id"],
            "base_model_id": existing.get("base_model_id"),
            "name": existing.get("name") or "Qwen 27B (iZothop)",
            "meta": meta,
            "params": params,
            "access_grants": existing.get("access_grants") or [],
            "is_active": True,
        }
        api_call(args.base_url, "/api/v1/models/model/update", body=form, token=token)
        print(f"MODEL {args.model_id}: updated with toolIds={default_tool_ids}")
    else:
        api_call(args.base_url, "/api/v1/models/create", body=model_payload, token=token)
        print(f"MODEL {args.model_id}: created with toolIds={default_tool_ids}")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
