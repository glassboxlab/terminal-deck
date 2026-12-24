import http.client
import json
import os
import re
import shlex
import sys
import tempfile
import threading
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "server"))
import demo  # noqa: E402
import terminals  # noqa: E402
from server import make_server  # noqa: E402

PS = """    1     0 ??       Ss   /sbin/launchd
  100     1 ??       S    /System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal
  101   100 ttys001  Ss   login
  102   101 ttys001  S    -zsh
  103   102 ttys001  S+   claude
  200     1 ??       S    /Applications/My Editor.app/Contents/MacOS/Editor
  201   200 ??       S    Editor Helper: pty-host
  202   201 ttys002  Ss+  /bin/zsh
  203   201 ttys003  Ss   /bin/zsh
  204   203 ttys003  S+   screen
  205   204 ??       Ss   SCREEN
  206   205 ttys004  Ss+  /bin/bash
  300     1 ttys005  Ss+  /bin/zsh
"""


class Terminals(unittest.TestCase):
    def test_parse_ps(self):
        got = {t["tty"]: t for t in terminals.parse_ps(PS)}
        self.assertEqual(sorted(got), ["ttys001", "ttys002", "ttys003"])      # not inside screen, not without an app
        self.assertEqual((got["ttys001"]["app"], got["ttys001"]["cmd"], got["ttys001"]["lead"]), ("Terminal", "claude", 103))
        self.assertEqual((got["ttys002"]["app"], got["ttys002"]["cmd"]), ("My Editor", ""))
        self.assertEqual(got["ttys002"]["appPath"], "/Applications/My Editor.app")
        self.assertEqual(got["ttys003"]["cmd"], "screen")
        self.assertEqual(terminals.parse_ps("junk\n\n1 2\n"), [])

    def test_window_bounds(self):
        self.assertEqual(terminals.bounds_args([250, 25, 1500, 900]), ["250", "25", "1500", "900"])
        for bad in (None, [], [0, 0, 10, 10], [0, 0, "x", 900], [0, 0, 1e3, 900], [True, 0, 900, 900], [0, 0, 10**6, 900]):
            self.assertEqual(terminals.bounds_args(bad), [])

    def test_layout_rects_fill_the_stage(self):
        b = [250, 34, 1496, 918]
        for kind in ("two", "focus", "four", "all"):
            for n in range(1, 12):
                rs = terminals.rects(kind, n, b)
                self.assertEqual(len(rs), n)
                self.assertEqual(sum((r[2] - r[0]) * (r[3] - r[1]) for r in rs), 1246 * 884, (kind, n))     # no gap, no overlap
                self.assertTrue(all(b[0] <= r[0] < r[2] <= b[2] and b[1] <= r[1] < r[3] <= b[3] for r in rs))

    def test_layout_picks_windows(self):
        ws = [{"id": i, "min": i == 3, "bounds": [0, 0, 500, 400], "ttys": ["ttys00%d" % i]} for i in range(1, 7)]
        ran = []
        with mock.patch.object(terminals, "windows", lambda: ws), \
                mock.patch.object(terminals, "_osa", lambda s, *a: ran.append([int(x) for x in a[::5]])):
            b = [250, 34, 1496, 918]
            got = terminals.layout("focus", ["ttys005"], b)           # the chosen one is the big one
            self.assertEqual((got["ttys"][0], got["tiles"][0][0], len(got["tiles"])), ("ttys005", 5, 4))
            self.assertEqual(got["was"][0], [5, 0, 0, 500, 400])      # its place before, to go back to
            terminals.layout("all", ["ttys003", "ttys006"], b)        # marked ones only, even from the Dock
            terminals.layout("all", [], b)
            self.assertEqual(ran, [[5, 1, 2, 4], [3, 6], [1, 2, 4, 5, 6]])
            with self.assertRaises(terminals.FocusError):
                terminals.layout("nope", [], b)

    def test_without_bounds_no_window_is_resized(self):
        term, ran = {"tty": "ttys001", "app": "Terminal"}, []
        with mock.patch.object(terminals, "_osa", lambda s, *a: ran.append((s, a)) or ("9" if s == terminals.TIDY else "ok")):
            terminals.focus("ttys001", [term], None)
            self.assertEqual(ran, [(terminals.RAISE, ("/dev/ttys001", "1"))])
            terminals.focus("ttys001", [term], [0, 0, 800, 600])      # one size for all: the others follow
            self.assertEqual(ran[-1][0], terminals.TIDY)

    def test_new_terminal_quotes_the_folder(self):
        ran = []
        old, terminals._osa = terminals._osa, lambda s, *a: ran.append(a) or "/dev/ttys042"
        try:
            with tempfile.TemporaryDirectory(suffix="a'; touch x") as d, mock.patch.object(sys, "platform", "darwin"):
                self.assertEqual(terminals.new(d)["tty"], "ttys042")
                self.assertEqual(shlex.split(ran[0][0]), ["cd", d, "&&", "clear"])
                terminals.new("/no/such/folder")
                self.assertEqual(ran[1], ("",))
        finally:
            terminals._osa = old

    def test_parse_screens(self):
        got = terminals.parse_screens("\x1e/dev/ttys001\x1f80\x1f\nhi  \n中文\n\n\x1e/dev/ttys002\x1f100\x1f\x1ejunk")
        self.assertEqual(got, {"ttys001": {"cols": 80, "text": "hi\n中文"}, "ttys002": {"cols": 100, "text": ""}})
        self.assertEqual(terminals.parse_screens(""), {})

    def test_focus_accepts_only_listed_ttys(self):
        ran = []
        old, terminals._run = terminals._run, lambda a, timeout=5: ran.append(a)
        try:
            for bad in ("", "ttys999", '" & do shell script "id', "../ttys001"):
                with self.assertRaises(terminals.FocusError):
                    terminals.focus(bad, terminals.parse_ps(PS))
            self.assertEqual(ran, [])
        finally:
            terminals._run = old

    def test_sessions(self):
        with tempfile.TemporaryDirectory() as d:
            rows = [{"pid": 1, "name": "A", "cwd": "/x", "status": "busy"}, {"pid": 2, "status": "idle", "statusUpdatedAt": 5},
                    {"pid": 3, "status": "idle"}, {"pid": 4, "status": "waiting"}, {"pid": "x"}, []]
            for i, r in enumerate(rows):
                with open(os.path.join(d, "%d.json" % i), "w") as fh:
                    json.dump(r, fh)
            with open(os.path.join(d, "bad.json"), "w") as fh:
                fh.write("{")
            ps = mock.Mock(stdout="  3 /bin/zsh -c source /h/shell-snapshots/a.sh\n  2 node\n")
            with mock.patch.object(terminals, "_run", lambda *a, **k: ps):
                got = terminals.sessions(d)
        self.assertEqual({p: v["status"] for p, v in got.items()}, {1: "working", 2: "your-turn", 3: "working", 4: "needs-you"})
        self.assertEqual((got[1]["name"], got[2]["since"]), ("A", 5))


class Http(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.srv = make_server("secret", source=demo)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()

    def req(self, method, path, body=None, key="secret", host=None):
        port = self.srv.server_address[1]
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        c.request(method, path, body, {"X-Deck-Key": key, "Host": host or "127.0.0.1:%d" % port})
        r = c.getresponse()
        data = r.read()
        c.close()
        return r.status, data

    def test_needs_the_key_and_the_right_host(self):
        self.assertEqual(self.req("GET", "/api/terminals")[0], 200)
        self.assertEqual(self.req("GET", "/?k=secret")[0], 200)
        for path in ("/", "/?k=no", "/?k=%C3%A9"):
            self.assertEqual(self.req("GET", path)[0], 403)
        self.assertEqual(self.req("GET", "/api/terminals", key="")[0], 403)
        self.assertEqual(self.req("POST", "/api/new", "{}", key="no")[0], 403)
        self.assertEqual(self.req("GET", "/api/terminals", host="evil.example")[0], 403)

    def test_bad_requests(self):
        for body in ("", "[]", "{", "x" * 70000):
            self.assertEqual(self.req("POST", "/api/focus", body)[0], 400)
        self.assertEqual(self.req("POST", "/api/nope", "{}")[0], 404)
        self.assertEqual(self.req("GET", "/api/nope")[0], 404)
        self.assertEqual(self.req("POST", "/api/focus", '{"tty": 5}')[0], 409)

    def test_the_page_shows_terminal_text_escaped(self):
        with open(os.path.join(ROOT, "server", "deck.html"), encoding="utf-8") as fh:
            page = fh.read()
        self.assertIn("${esc(thumbText(t))}", page)


if __name__ == "__main__":
    unittest.main()
