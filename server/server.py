"""The small local server behind the deck. It listens on 127.0.0.1 only, on a free port, and answers only
requests that carry the key the app made up when it started: the page shows what is in your terminals."""
import argparse
import hmac
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import terminals

HERE = os.path.dirname(os.path.abspath(__file__))
MAX_BODY = 64 * 1024


class Handler(BaseHTTPRequestHandler):
    key, source, protocol_version = "", terminals, "HTTP/1.0"

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        if not isinstance(body, bytes):
            body = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; connect-src 'self'; style-src 'unsafe-inline'; "
                         "script-src 'unsafe-inline'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(body)

    def _allowed(self, given):
        host = (self.headers.get("Host") or "").rsplit(":", 1)[0]
        if host == "127.0.0.1" and hmac.compare_digest(given.encode("utf-8", "replace"), self.key.encode()):
            return True
        self._send(403, {"error": "forbidden"})
        return False

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/":
            if self._allowed(parse_qs(u.query).get("k", [""])[0]):
                with open(os.path.join(HERE, "deck.html"), "rb") as fh:
                    self._send(200, fh.read(), "text/html; charset=utf-8")
        elif self._allowed(self.headers.get("X-Deck-Key") or ""):
            if u.path == "/api/terminals":
                self._answer(self.source.listing)
            else:
                self._send(404, {"error": "not found"})

    def do_POST(self):
        if not self._allowed(self.headers.get("X-Deck-Key") or ""):
            return
        try:
            n = int(self.headers.get("Content-Length") or 0)
            b = json.loads(self.rfile.read(n)) if 0 < n <= MAX_BODY else None
        except ValueError:
            b = None
        if not isinstance(b, dict):
            return self._send(400, {"error": "expected a JSON object"})
        tty = b.get("tty") if isinstance(b.get("tty"), str) else ""
        ttys = [x for x in b["ttys"] if isinstance(x, str)] if isinstance(b.get("ttys"), list) else []
        src, bounds = self.source, b.get("bounds")
        act = {"/api/focus": lambda: src.focus(tty, bounds=bounds, activate=b.get("activate") is not False),
               "/api/new": lambda: src.new_beside(tty, bounds),
               "/api/layout": lambda: src.layout(str(b.get("kind")), ttys, bounds)}.get(urlparse(self.path).path)
        return self._answer(act) if act else self._send(404, {"error": "not found"})

    def _answer(self, act):
        try:
            code, out = 200, act()
        except terminals.FocusError as e:
            code, out = 409, {"error": str(e)}
        except Exception as e:      # one bad request must not take the deck down
            print("terminal-deck: %r" % e, file=sys.stderr)
            code, out = 500, {"error": "internal error"}
        try:
            self._send(code, out)
        except (BrokenPipeError, ConnectionResetError):
            pass


class Server(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 64


def make_server(key, port=0, source=terminals):
    return Server(("127.0.0.1", port), type("BoundHandler", (Handler,), {"key": key, "source": source}))


def leave_with_parent():
    """The app started this server; when the app is gone, however it ended, the server goes too."""
    parent = os.getppid()
    while os.getppid() == parent:
        time.sleep(2)
    os._exit(0)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--demo", action="store_true", help="made-up terminals; open the printed address in a browser")
    a = ap.parse_args()
    key = os.environ.pop("TERMINAL_DECK_KEY", "") or os.urandom(24).hex()
    source = terminals
    if a.demo:
        import demo as source
    srv = make_server(key, a.port, source)
    if a.demo:
        print("http://127.0.0.1:%d/?k=%s" % (srv.server_address[1], key), flush=True)
    else:
        print("PORT %d" % srv.server_address[1], flush=True)
        threading.Thread(target=leave_with_parent, daemon=True).start()
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
