"""Made-up terminals for screenshots and for trying the page in a browser."""
import time

from terminals import FocusError

_T = [
    ("Terminal", "api-gateway", "Add rate limiting", "claude", "working", 0, """> Add rate limiting to the public routes

* I'll use a token bucket per API key and keep the counters in Redis.

* Update(src/middleware/limit.ts)
  +  const left = await bucket.take(key)
  +  if (left < 0) return res.status(429).end()

* Bash(npm test)
  Running 84 tests...
  tokens 12.4k"""),
    ("Terminal", "checkout-web", "Fix the coupon bug", "claude", "your-turn", 3, """* The total was rounded before the coupon was applied.
  I moved the rounding to the end and added a test.

  Test Files  12 passed (12)
       Tests  96 passed (96)

  Should I open a pull request?"""),
    ("Terminal", "data-pipeline", "Speed up the nightly job", "claude", "needs-you", 1, """* Bash(python jobs/nightly.py --dry-run)

  Reads 4.1M rows, writes nothing.

  Do you want to proceed?
  > 1. Yes
    2. No, and tell Claude what to do differently"""),
    ("Terminal", "docs-site", "", "npm", "", None, """> docs-site@2.4.0 dev
> vite

  VITE v7.1.2  ready in 214 ms

  Local:   http://localhost:5173/
  14:02:11 [vite] hmr update /src/pages/start.md
  14:02:37 [vite] hmr update /src/pages/start.md"""),
    ("Terminal", "ml-notes", "Explain the attention plot", "claude", "your-turn", 46, """* Head 3 learns to look at the previous token.
  You can see it as the bright line just below the
  diagonal. The other heads stay close to uniform.

  I saved the plot to figures/heads.png."""),
    ("Terminal", "server-logs", "", "ssh", "", None, """14:01:58 GET /v1/orders 200 18ms
14:01:59 GET /v1/orders/881 200 9ms
14:02:03 POST /v1/orders 201 41ms
14:02:04 GET /health 200 1ms
14:02:09 GET /v1/orders 200 17ms"""),
    ("Cursor", "mobile-app", "Dark mode for settings", "claude", "working", 0, ""),
    ("Cursor", "mobile-app", "", "", "", None, ""),
]


def listing():
    now = int(time.time() * 1000)
    return {"now": now, "front": "ttys000", "terminals": [
        {"tty": "ttys%03d" % i, "app": app, "exact": app == "Terminal", "cmd": cmd, "title": title, "status": st,
         "since": None if ago is None else now - ago * 60000, "folder": "~/code/" + folder, "text": text}
        for i, (app, folder, title, cmd, st, ago, text) in enumerate(_T)]}


def focus(*a, **k):
    raise FocusError("Demo data: there is no real window behind this card")


new_beside = layout = focus
