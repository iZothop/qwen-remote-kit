"""
title: Чтение веб-страниц (Qwen Remote)
author: iZothop
version: 1.0.0
description: Загрузка текста публичной веб-страницы или JSON по URL.
"""
import html
import ipaddress
import json
import re
import socket
import urllib.parse
import urllib.request


def _is_public_host(hostname: str) -> bool:
    if not hostname:
        return False
    if hostname.lower() in ("localhost", "127.0.0.1", "::1"):
        return False
    try:
        infos = socket.getaddrinfo(hostname, None)
        for info in infos:
            ip = ipaddress.ip_address(info[4][0])
            if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved:
                return False
        return True
    except Exception:
        return False


class Tools:
    def fetch_url(self, url: str, max_chars: int = 10000) -> str:
        """Скачать текст публичной страницы по http/https URL."""
        try:
            u = urllib.parse.urlparse(url.strip())
            if u.scheme not in ("http", "https"):
                return json.dumps({"error": "Only http/https URLs are allowed"}, ensure_ascii=False)
            if not _is_public_host(u.hostname or ""):
                return json.dumps({"error": "Private or local addresses are blocked"}, ensure_ascii=False)
            req = urllib.request.Request(url.strip(), headers={"User-Agent": "QwenRemote/1.0"})
            with urllib.request.urlopen(req, timeout=15) as resp:
                ctype = resp.headers.get("Content-Type", "")
                raw = resp.read(512_000).decode("utf-8", errors="replace")
            if "html" in ctype.lower():
                text = re.sub(r"(?is)<(script|style).*?>.*?</\1>", " ", raw)
                text = html.unescape(re.sub(r"(?s)<[^>]+>", " ", text))
                text = re.sub(r"\s+", " ", text).strip()
            else:
                text = raw
            cap = max(500, min(int(max_chars), 20000))
            return json.dumps({
                "url": url,
                "content_type": ctype,
                "truncated": len(text) > cap,
                "text": text[:cap],
            }, ensure_ascii=False)
        except Exception as e:
            return json.dumps({"error": str(e)}, ensure_ascii=False)
