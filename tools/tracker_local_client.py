#!/usr/bin/env python3
"""Local tracker upload receiver (no dependencies).

  python3 tools/tracker_local_client.py [--port 47810] [--inbox path]

GET  /health        -> {"ok": true}
POST /tracker/upload -> store one JSON line in the local-client inbox and return {"ok": true, "received": N}
All received data is local: ~/Library/Application Support/FirestoneUIPrototype/local_client_inbox.jsonl
"""
import argparse, json, os, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def default_inbox():
    return Path.home() / "Library" / "Application Support" / "FirestoneUIPrototype" / "local_client_inbox.jsonl"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=47810)
    ap.add_argument("--inbox", default=str(default_inbox()))
    args = ap.parse_args()
    inbox = Path(args.inbox)
    inbox.parent.mkdir(parents=True, exist_ok=True)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *a):
            print("[local-client]", fmt % a, flush=True)

        def send_json(self, code, obj):
            b = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(b)))
            self.end_headers()
            self.wfile.write(b)

        def do_GET(self):
            if self.path == "/health":
                self.send_json(200, {"ok": True, "service": "tracker-local-client", "port": args.port})
            else:
                self.send_json(404, {"ok": False})

        def do_POST(self):
            if self.path != "/tracker/upload":
                self.send_json(404, {"ok": False}); return
            try:
                n = int(self.headers.get("Content-Length", "0"))
                payload = json.loads(self.rfile.read(n).decode("utf-8"))
                rec = {"receivedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "payload": payload}
                with inbox.open("a", encoding="utf-8") as f:
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")
                self.send_json(200, {"ok": True, "received": True, "inbox": str(inbox)})
            except Exception as e:
                self.send_json(400, {"ok": False, "error": str(e)})

    srv = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"tracker local client listening on http://127.0.0.1:{args.port} -> {inbox}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
