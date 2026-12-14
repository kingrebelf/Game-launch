#!/usr/bin/env python3
"""A stand-in store for trying the launcher's look without a real server.

    python tools/mock_store.py [PORT] [--theme theme.json]
    godot --path launcher -- --store=http://127.0.0.1:PORT --tour=/tmp/shots --tour-look

Serves /store/config and /launcher/feed with a sample game, news, patch notes and deals.
--theme lays a theme file ({"game": {...}, "theme": {...}}, see app/brand.gd) over the
sample. Nothing here signs in or downloads."""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port = 24653
extra = {}
args = sys.argv[1:]
while args:
    a = args.pop(0)
    if a == "--theme":
        with open(args.pop(0), encoding="utf-8") as f:
            extra = json.load(f)
    elif a.isdigit():
        port = int(a)

now = int(time.time())
notes = {
    "title": "Spring Update",
    "summary": "New maps, a faster installer and a pile of fixes.",
    "features": ["Two new maps", "Controller rebinding", "Faster downloads"],
    "fixes": ["Fixed a crash when alt-tabbing", "Menus remember where you scrolled"],
    "teaser": "Something big is coming next month.",
}
build = {"version": "1.4.0", "published": now - 86400, "notes": notes, "download": 1.9e9, "size": 4.2e9}
old = {"version": "1.3.2", "published": now - 9 * 86400, "download": 1.8e9, "size": 4.1e9,
       "notes": {"title": "Hotfix", "summary": "Small fixes.", "fixes": ["Fixed audio cutting out"]}}
FEED = {
    "now": now,
    "game": {"name": "Sample Game", "short": "SG"},
    "theme": {"text": {"tagline": "A sample game", "pitch": "This is what a game's feed looks like."}},
    "latest": build,
    "builds": [build, old],
    "news": [
        {"title": "Weekend event", "body": "Double rewards all weekend long.", "tag": "EVENT", "at": now - 3600},
        {"title": "Patch 1.4.0 is out", "body": "Read the patch notes for everything that changed.", "tag": "PATCH", "at": now - 86400},
    ],
    "deals": {"ends": now + 3 * 3600, "items": [
        {"key": "sku_a", "title": "Gold finish", "kind": "skin", "pct": 40, "cents": 499, "sale": 299},
        {"key": "sku_b", "title": "Carbon finish", "kind": "skin", "pct": 25, "cents": 399, "sale": 299},
        {"key": "sku_c", "title": "Neon pack", "kind": "pack", "pct": 50, "cents": 999, "sale": 499},
    ]},
}
for k, v in extra.items():
    FEED[k] = v


class H(BaseHTTPRequestHandler):
    def _json(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.startswith("/store/config"):
            return self._json(200, {"google": True})
        if self.path.startswith("/launcher/feed"):
            FEED["now"] = int(time.time())
            return self._json(200, FEED)
        return self._json(404, {"error": "not here"})

    def do_POST(self):
        return self._json(403, {"error": "the mock store doesn't sign in", "why": "sign_in"})

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    print(f"mock store on http://127.0.0.1:{port}")
    ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
