"""
title: Ghidra MCP (Optional, Qwen Remote)
author: iZothop
version: 1.0.0
description: Необязательный мост к локальному pyghidra-mcp (127.0.0.1:8001). Требует локально установленной Ghidra.
"""
import json
import urllib.request
from pydantic import BaseModel, Field


class Tools:
    class Valves(BaseModel):
        mcp_url: str = Field(default="http://127.0.0.1:8001/mcp", description="Адрес локального pyghidra-mcp.")

    def __init__(self):
        self.valves = self.Valves()

    def ghidra_health(self) -> str:
        """Проверить доступность локального сервера pyghidra-mcp."""
        try:
            req = urllib.request.Request(self.valves.mcp_url, method="GET")
            with urllib.request.urlopen(req, timeout=5) as r:
                return json.dumps({"status": r.status, "url": self.valves.mcp_url}, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": f"Local pyghidra-mcp not reachable: {e}"}, ensure_ascii=False)
