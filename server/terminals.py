"""Every open terminal on this Mac in one list, and a way to bring one of them to the front.

The list comes from `ps` and `lsof`. Only program names are kept, never their arguments, because arguments can
hold keys. The state of Claude Code sessions comes from the small files it keeps in ~/.claude/sessions. Reading
what Terminal shows and moving its windows goes through AppleScript; macOS asks once for permission."""
import glob
import json
import os
import re
import shlex
import subprocess
import sys
import threading
import time
from collections import Counter

SHELLS = {"zsh", "bash", "fish", "sh", "tcsh", "ksh", "dash", "login"}
AGENTS = {"claude": "claude", "codex": "codex", "agy": "agy"}
APP_RE = re.compile(r"^(.*?/([^/]+)\.app)/Contents/")
EXACT = {"Terminal"}            # apps where the very window can be raised; for the others, the app

# argv: tty, "1" to make Terminal the active app, then optionally left top right bottom to place the window
RAISE = """on run argv
  tell application "Terminal"
    repeat with w in windows
      try
        repeat with t in tabs of w
          if tty of t is (item 1 of argv) then
            set wid to id of w
            if miniaturized of w then set miniaturized of w to false
            set selected of t to true
            if (count of argv) is 6 then set bounds of window id wid to ¬
              {(item 3 of argv) as integer, (item 4 of argv) as integer, (item 5 of argv) as integer, (item 6 of argv) as integer}
            if (item 2 of argv) is "1" then activate
            repeat 15 times          -- a window coming out of the Dock takes a moment to accept its place
              set index of window id wid to 1
              delay 0.05
              if id of front window is wid and not (miniaturized of window id wid) then return "ok"
            end repeat
            return "stuck"
          end if
        end repeat
      end try
    end repeat
  end tell
  return "gone"
end run"""

NEW = """on run argv
  tell application "Terminal"
    set t to do script (item 1 of argv)
    activate
    return tty of t
  end tell
end run"""

# one line per window, front to back: id, minimized, left, top, right, bottom, tty of every tab
WINDOWS = """tell application "Terminal"
  set out to ""
  repeat with k in (get id of every window)
    try
      set w to window id k
      set b to bounds of w
      set ln to (k as text) & " " & (miniaturized of w) & " " & (item 1 of b) & " " & (item 2 of b) & " " & (item 3 of b) & " " & (item 4 of b)
      repeat with i from 1 to count of tabs of w
        set ln to ln & " " & (tty of tab i of w)
      end repeat
      set out to out & ln & linefeed
    end try
  end repeat
  return out
end tell"""

# argv: window id, left, top, right, bottom, again and again; the first one ends up in front
PLACE = """on run argv
  tell application "Terminal"
    set n to (count of argv) div 5
    repeat with k from n to 1 by -1
      set o to (k - 1) * 5
      try
        set wid to (item (o + 1) of argv) as integer
        if miniaturized of window id wid then set miniaturized of window id wid to false
        set bounds of window id wid to {(item (o + 2) of argv) as integer, (item (o + 3) of argv) as integer, (item (o + 4) of argv) as integer, (item (o + 5) of argv) as integer}
        set index of window id wid to 1
      end try
    end repeat
    activate
    return n
  end tell
end run"""


# every window that is not in the Dock goes to the same place, one behind the other; the order stays
TIDY = """on run argv
  set b to {(item 1 of argv) as integer, (item 2 of argv) as integer, (item 3 of argv) as integer, (item 4 of argv) as integer}
  tell application "Terminal"
    set n to 0
    repeat with k in (get id of every window)
      try
        if not (miniaturized of window id k) then
          set bounds of window id k to b
          set n to n + 1
        end if
      end try
    end repeat
    return n
  end tell
end run"""


# `contents of t` would only dereference the loop variable, so tabs are addressed by number
SCREENS = """tell application "Terminal"
  set out to ""
  repeat with w in windows
    try
      repeat with i from 1 to count of tabs of w
        set out to out & (character id 30) & (tty of tab i of w) & (character id 31) ¬
          & (number of columns of tab i of w) & (character id 31) & (contents of tab i of w)
      end repeat
    end try
  end repeat
  return out
end tell"""

_LOCK = threading.Lock()
_SCREENS = {"t": 0.0, "v": {}}


class FocusError(Exception):
    pass


def supported():
    return sys.platform == "darwin"


def _run(args, timeout=5):
    try:
        return subprocess.run(args, capture_output=True, text=True, errors="replace", timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


def parse_ps(text):
    """[{tty, app, appPath, pids, lead, cmd}] from `ps -axo pid=,ppid=,tty=,stat=,comm=` output. Terminals
    inside `screen` or `tmux` have no window of their own and are left out."""
    procs = {}
    for ln in text.splitlines():
        p = ln.split(None, 4)
        if len(p) == 5 and p[0].isdigit() and p[1].isdigit():
            procs[int(p[0])] = {"ppid": int(p[1]), "tty": p[2], "stat": p[3], "comm": p[4].strip()}
    ttys = {}
    for pid, p in procs.items():
        if p["tty"].startswith("tty"):
            ttys.setdefault(p["tty"], []).append(pid)
    out = []
    for tty, pids in ttys.items():
        top = next((x for x in pids if procs.get(procs[x]["ppid"], {}).get("tty") != tty), None)
        app, cur, hops = None, procs[top]["ppid"] if top else 0, 0
        while cur in procs and hops < 20:
            if procs[cur]["tty"].startswith("tty"):      # started from another terminal: screen, tmux, script
                break
            m = APP_RE.match(procs[cur]["comm"])
            if m:
                app = m
                break
            cur, hops = procs[cur]["ppid"], hops + 1
        if not app:
            continue
        def name(x):
            return os.path.basename(procs[x]["comm"]).lstrip("-")
        front = [x for x in sorted(pids) if "+" in procs[x]["stat"] and name(x) not in SHELLS]
        agent = next((x for x in front if name(x) in AGENTS), None)
        lead = agent or (front[0] if front else max(pids))
        out.append({"tty": tty, "app": app.group(2), "appPath": app.group(1), "pids": pids, "lead": lead,
                    "cmd": name(lead) if front else ""})
    return sorted(out, key=lambda t: t["tty"])


def scan():
    res = _run(["ps", "-axo", "pid=,ppid=,tty=,stat=,comm="]) if supported() else None
    return parse_ps(res.stdout) if res else []


def folders(pids):
    """{pid: current folder}"""
    res = _run(["lsof", "-a", "-d", "cwd", "-Fpn", "-p", ",".join(map(str, pids))]) if pids else None
    out, pid = {}, None
    for ln in (res.stdout if res else "").splitlines():
        if ln[:1] == "p" and ln[1:].isdigit():
            pid = int(ln[1:])
        elif ln[:1] == "n" and pid:
            out[pid] = ln[1:]
    return out


def _clean(text):
    return "\n".join(ln.rstrip() for ln in text.replace("\r", "\n").split("\n")).strip("\n")


def parse_screens(text):
    """{tty: {cols, text}} from the output of SCREENS."""
    out = {}
    for part in text.split("\x1e")[1:]:
        p = part.split("\x1f", 2)
        if len(p) == 3 and p[1].strip().isdigit():
            out[os.path.basename(p[0])] = {"cols": int(p[1]), "text": _clean(p[2])}
    return out


def screens(ttl=2.0):
    """What every Terminal.app tab shows now, minimized ones too. Kept for 2 s; empty if macOS said no."""
    with _LOCK:
        if time.time() - _SCREENS["t"] > ttl:
            res = _run(["osascript", "-e", SCREENS], timeout=20)
            _SCREENS["v"] = parse_screens(res.stdout) if res and not res.returncode else {}
            _SCREENS["t"] = time.time()
        return _SCREENS["v"]


def bounds_args(b):
    """[left, top, right, bottom] as osascript arguments; [] if it is missing or not a sensible window."""
    if not isinstance(b, list) or len(b) != 4 or not all(type(x) is int and abs(x) < 30000 for x in b):
        return []
    return [str(x) for x in b] if b[2] - b[0] >= 200 and b[3] - b[1] >= 150 else []


def _osa(script, *args):
    res = _run(["osascript", "-e", script, *args], timeout=30)
    if not res or res.returncode:
        if res and "-1743" in res.stderr:
            raise FocusError("macOS blocked it: allow it in System Settings > Privacy & Security > Automation")
        raise FocusError("Terminal did not answer")
    return res.stdout.strip()


def tidy(bounds):
    args = bounds_args(bounds)
    if not args:
        raise FocusError("No room for the windows")
    return {"ok": True, "windows": int(_osa(TIDY, *args) or 0)}


def windows():
    """[{id, min, bounds, ttys}] of Terminal.app, front to back."""
    out = []
    for ln in _osa(WINDOWS).splitlines():
        p = ln.split()
        if len(p) >= 6:
            out.append({"id": int(p[0]), "min": p[1] == "true", "bounds": [int(x) for x in p[2:6]],
                        "ttys": [os.path.basename(x) for x in p[6:]]})
    return out


LAYOUTS = {"two": 2, "focus": 4, "four": 4, "all": 0}      # name: how many windows, 0 = every one


def rects(kind, n, b):
    """Where n windows go inside b = [left, top, right, bottom], the most important one first."""
    x0, y0, x1, y1 = b
    w, h = x1 - x0, y1 - y0
    if n < 2:
        return [list(b)] * n
    if kind == "focus":              # one big, the others small in a column beside it
        cut = x0 + w * 2 // 3
        return [[x0, y0, cut, y1]] + [[cut, y0 + h * i // (n - 1), x1, y0 + h * (i + 1) // (n - 1)] for i in range(n - 1)]
    cols = next(c for c in range(1, n + 1) if c * c >= n)
    rows = -(-n // cols)
    out = []
    for i in range(n):
        r = i // cols
        in_row = min(cols, n - r * cols)      # the last row fills the width
        c = i - r * cols
        out.append([x0 + w * c // in_row, y0 + h * r // rows, x0 + w * (c + 1) // in_row, y0 + h * (r + 1) // rows])
    return out


def layout(kind, ttys, bounds):
    """Arrange the windows of `ttys`, then the ones in front, up to what the layout holds."""
    if kind not in LAYOUTS or not bounds_args(bounds):
        raise FocusError("No room for the windows")
    ws = windows()
    chosen = []
    for t in ttys:
        w = next((w for w in ws if t in w["ttys"]), None)
        if w and w not in chosen:
            chosen.append(w)
    picked = len(chosen)
    chosen += [w for w in ws if w not in chosen and not w["min"]]
    size = LAYOUTS[kind]
    if picked > 1:      # several were marked: exactly those, up to a full screen of them
        chosen = chosen[:min(picked, size or picked)]
    elif size:
        chosen = chosen[:size]
    tiles = [[w["id"]] + r for w, r in zip(chosen, rects(kind, len(chosen), bounds))]
    if tiles:
        _osa(PLACE, *(str(x) for t in tiles for x in t))
    was = [[w["id"]] + w["bounds"] for w in chosen]       # to go back there after the layout
    return {"ok": True, "tiles": tiles, "was": was, "ttys": [next((t for t in ttys if t in w["ttys"]), w["ttys"][0]) for w in chosen]}


def new(folder="", bounds=None):
    """Open a new Terminal window, in a folder that exists or else in the home folder."""
    if not supported():
        raise FocusError("This needs macOS")
    tty = os.path.basename(_osa(NEW, "cd %s && clear" % shlex.quote(folder) if folder and os.path.isdir(folder) else ""))
    if bounds_args(bounds):
        _osa(RAISE, "/dev/" + tty, "1", *bounds_args(bounds))
    return {"ok": True, "tty": tty}


def focus(tty, terms=None, bounds=None, activate=True):
    """Bring the terminal to the front. Only a tty that is in the list right now is accepted."""
    t = next((x for x in (scan() if terms is None else terms) if x["tty"] == tty), None)
    if not t:
        raise FocusError("That terminal is closed")
    if t["app"] in EXACT:
        said = _osa(RAISE, "/dev/" + tty, "1" if activate else "0", *bounds_args(bounds))
        if said != "ok":
            raise FocusError("Terminal did not bring that window forward" if said == "stuck" else "That window is closed")
        if bounds_args(bounds):         # one size for all: the others line up behind it, so nothing sticks out or covers the list
            tidy(bounds)
        return {"ok": True, "exact": True, "app": t["app"]}
    if not activate:
        return {"ok": True, "exact": False, "app": t["app"], "quiet": True}
    res = _run(["open", "-a", t["appPath"]], timeout=10)
    if not res or res.returncode:
        raise FocusError("Could not open " + t["app"])
    return {"ok": True, "exact": False, "app": t["app"]}


# ------------------------------------------------------------ Claude Code sessions
def count_jobs(ps_out):
    """{parent pid: running shell commands} from `ps -axo ppid=,command=`. Claude Code starts every command
    through a file in its shell-snapshots folder."""
    out = Counter()
    for ln in ps_out.splitlines():
        ppid, _, cmd = ln.strip().partition(" ")
        if ppid.isdigit() and "/shell-snapshots/" in cmd:
            out[int(ppid)] += 1
    return out


def sessions(folder=None):
    """{pid: {name, cwd, status, since}} of running Claude Code sessions. One that ended its turn but left
    commands running goes on by itself, so it counts as working."""
    found, jobs = {}, None
    for f in glob.glob(os.path.join(folder or os.path.expanduser("~/.claude/sessions"), "*.json")):
        try:
            with open(f, encoding="utf-8") as fh:
                d = json.load(fh)
        except (OSError, ValueError):
            continue
        if not isinstance(d, dict) or type(d.get("pid")) is not int:
            continue
        raw = d.get("status")
        st = {"busy": "working", "shell": "working", "waiting": "needs-you", "idle": "your-turn"}.get(raw, "")
        if raw == "idle":
            if jobs is None:
                res = _run(["ps", "-axo", "ppid=,command="])
                jobs = count_jobs(res.stdout if res else "")
            st = "working" if jobs[d["pid"]] else st
        since = d.get("statusUpdatedAt")
        found[d["pid"]] = {"name": str(d.get("name") or "")[:200], "cwd": str(d.get("cwd") or ""), "status": st,
                           "since": since if type(since) in (int, float) else None}
    return found


def short(path):
    home = os.path.expanduser("~")
    return "~" + path[len(home):] if path == home or path.startswith(home + "/") else path


def listing():
    """Everything the deck shows."""
    terms, live, shown = scan(), sessions(), screens()
    cwds = folders([t["lead"] for t in terms])
    out = []
    for t in terms:
        s = next((live[p] for p in t["pids"] if p in live), {})
        cwd = s.get("cwd") or cwds.get(t["lead"], "")
        out.append({"tty": t["tty"], "app": t["app"], "exact": t["app"] in EXACT, "cmd": t["cmd"], "title": s.get("name", ""),
                    "status": s.get("status", ""), "since": s.get("since"), "folder": short(cwd),
                    "text": shown.get(t["tty"], {}).get("text", "")})
    return {"now": int(time.time() * 1000), "terminals": out, "front": next(iter(shown), "")}


def new_beside(tty, bounds):
    """A new window, in the folder of the terminal `tty` if one is given."""
    lead = next((t["lead"] for t in scan() if t["tty"] == tty), None)
    return new(folders([lead]).get(lead, "") if lead else "", bounds)
