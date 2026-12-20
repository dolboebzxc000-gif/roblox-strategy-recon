#!/usr/bin/env python
"""Клиент к MCP-серверу Real Executor.

    python mcp.py tools [фильтр]
    python mcp.py call <tool> '<json args>'
    python mcp.py call <tool>            # args = {}
    python mcp.py ping
"""
import json, sys, urllib.request, urllib.error, pathlib

def _endpoint_guess():
    import os
    cands = []
    la = os.environ.get("LOCALAPPDATA")
    if la:
        cands.append(pathlib.Path(la) / "Real/data/sessions/mcp/endpoint.json")
    cands.append(pathlib.Path.home() / "AppData/Local/Real/data/sessions/mcp/endpoint.json")
    hd, hp = os.environ.get("HOMEDRIVE"), os.environ.get("HOMEPATH")
    if hd and hp:
        cands.append(pathlib.Path(hd + hp) / "AppData/Local/Real/data/sessions/mcp/endpoint.json")
    for c in cands:
        if c.exists():
            return c
    return cands[0]


EP = _endpoint_guess()


class Mcp:
    def __init__(self):
        ep = json.loads(EP.read_text(encoding="utf-8"))
        self.base = f"http://127.0.0.1:{ep['port']}/mcp"
        self.token = ep["token"]
        self.sid = None
        self.n = 0
        self._post({
            "jsonrpc": "2.0", "id": self._id(), "method": "initialize",
            "params": {"protocolVersion": "2025-03-26", "capabilities": {},
                       "clientInfo": {"name": "pi-agent", "version": "1.0"}},
        }, want_sid=True)
        self._post({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def _id(self):
        self.n += 1
        return self.n

    def _post(self, body, want_sid=False):
        h = {"Authorization": "Bearer " + self.token, "Content-Type": "application/json",
             "Accept": "application/json, text/event-stream"}
        if self.sid:
            h["Mcp-Session-Id"] = self.sid
        req = urllib.request.Request(self.base, data=json.dumps(body).encode(), headers=h)
        try:
            r = urllib.request.urlopen(req, timeout=130)
        except urllib.error.HTTPError as e:
            return {"_http_error": e.code, "_body": e.read().decode("utf-8", "replace")[:500]}
        if want_sid:
            self.sid = r.headers.get("Mcp-Session-Id") or r.headers.get("mcp-session-id") or self.sid
        txt = r.read().decode("utf-8", "replace")
        for ln in txt.splitlines():
            ln = ln.strip()
            if ln.startswith("data:"):
                cand = ln[5:].strip()
                if cand.startswith("{"):
                    try:
                        return json.loads(cand)
                    except Exception:
                        pass
        try:
            return json.loads(txt)
        except Exception:
            return {"_raw": txt[:1000]}

    def tools(self, filt=None):
        d = self._post({"jsonrpc": "2.0", "id": self._id(), "method": "tools/list", "params": {}})
        out = []
        for t in d.get("result", {}).get("tools", []):
            if filt and filt.lower() not in t["name"].lower() and filt.lower() not in (t.get("description") or "").lower():
                continue
            props = {k: (v.get("type") or "") for k, v in (t.get("inputSchema") or {}).get("properties", {}).items()}
            desc = (t.get("description") or "").split("\n")[0][:150]
            out.append((t["name"], props, desc))
        return out

    def call(self, name, args=None):
        body = {"jsonrpc": "2.0", "id": self._id(), "method": "tools/call",
                "params": {"name": name, "arguments": args or {}}}
        return self._post(body)


def text_of(resp):
    """Достать человекочитаемый текст из ответа tools/call."""
    if "_http_error" in resp or "_raw" in resp:
        return json.dumps(resp, ensure_ascii=False)
    res = resp.get("result") or {}
    parts = []
    for c in res.get("content") or []:
        if c.get("type") == "text":
            parts.append(c.get("text", ""))
        else:
            parts.append(f"<{c.get('type')}>")
    if not parts and "error" in resp:
        parts.append(json.dumps(resp["error"], ensure_ascii=False))
    return "\n".join(parts)


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return
    cmd = sys.argv[1]
    m = Mcp()
    if cmd == "tools":
        filt = sys.argv[2] if len(sys.argv) > 2 else None
        for name, props, desc in m.tools(filt):
            print(f"{name}  {props}\n    {desc}")
    elif cmd == "call":
        name = sys.argv[2]
        args = json.loads(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].strip() else {}
        print(text_of(m.call(name, args)))
    elif cmd == "ping":
        print(text_of(m.call("ping", {})))
    else:
        print(__doc__)


if __name__ == "__main__":
    main()
