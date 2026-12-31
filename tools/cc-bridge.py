#!/usr/bin/env python3
"""cc-bridge: remote control of Claude Code sessions (in tmux) from the Kobo app "Claude Code".

Runs on the PC. Every Claude Code session that lives in a tmux pane (any tmux server of this
user: the default one, nodeterm's `-L node-terminal`, ...) can be watched and driven:
screen text, typed messages (bracketed paste), keys (Enter, Esc, arrows, 1/2/3 for permission
prompts, Shift+Tab for the mode, Ctrl-C), plus new sessions in a project folder.

  python3 tools/cc-bridge.py                 # serve on the LAN (port 8765 by default)
  python3 tools/cc-bridge.py --show-config   # print host/port/token for the Kobo
  python3 tools/cc-bridge.py --kobo /run/media/$USER/KOBOeReader   # write the Kobo's config
  python3 tools/cc-bridge.py --ota-ref origin/some-branch   # Kobo updates come from that branch

Updates (the Kobo's Updates app) are served from this checkout's apps/ folder, or with --ota-ref from
a git branch: the bridge fetches it from GitHub at most once a minute and serves the files straight
from git, so a branch reaches the Kobo without merging it to master or touching this checkout.

YouTube for the Kobo (optional, /api/yt/*): with yt-dlp and ffmpeg installed on this PC, the YouTube app's
Native engine can play videos that the PC fetched and transcoded to exactly the Kobo player's size, H.264
Baseline at 10 fps with AAC sound (about 2.3-2.7x less decoding work on the Kobo under qemu, not yet measured
on a Kobo; see "YouTube for the Kobo" below). Setup:
  sudo apt install ffmpeg pipx && pipx ensurepath && pipx install yt-dlp   # update often: pipx upgrade yt-dlp
  (or `pip install --user -U yt-dlp`), then start this bridge from a shell where `yt-dlp --version` works (it
  looks yt-dlp and ffmpeg up on PATH). On the Kobo: YouTube > Playback & e-ink settings > Engine: Native, and
  PC transcode (Native): on (setting key yt_pc_transcode). If the bridge doesn't answer, the Kobo plays the
  video with Chromium as usual. Step by step: docs/guide.md, "YouTube: faster video".
Transcodes are kept in ~/.cache/kobotools/yt (newest kept, 4 GB by default).
The bridge also hands the Kobo the video's captions (yt-dlp's subtitle / automatic caption track, as WebVTT),
stops its ffmpeg as soon as the Kobo seeks or closes the video, and can serve the picture as a panel-ready
1-bit KTVR stream (format "ktvr-bw"; needs numpy for tools/ktv-prerender.py).

Security: anyone with the token can type into your Claude Code sessions (= run commands on this
PC). The token lives in ~/.config/kobotools/cc-bridge.json (mode 600); every request must carry
it. Use it on a home network only. Stdlib only, no dependencies.
"""
import argparse
import glob
import hashlib
import hmac
import json
import os
import re
import secrets
import select
import shlex
import shutil
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

CONF_PATH = os.path.expanduser("~/.config/kobotools/cc-bridge.json")
OWN_SOCKET = "kobo"  # tmux -L kobo: sessions started from the Kobo
PROJECTS = os.path.expanduser("~/.claude/projects")
ALLOWED_KEYS = {
    "Enter", "Escape", "Up", "Down", "Left", "Right", "Tab", "BTab", "Space", "BSpace",
    "PageUp", "PageDown", "Home", "End", "C-c", "C-d", "C-o", "C-r", "C-t", "C-l", "C-u",
    "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "y", "n", "!", "/", "#", "?",
    "C-w", "C-a", "C-e", "C-k", "C-g", "C-b", "C-f", "C-p", "C-n", "C-v", "C-z", "M-Enter", "S-Enter",
    "WheelUp", "WheelDown",  # mouse wheel (SGR) for fullscreen apps such as Claude Code's TUI
}
WHEEL_NOTCHES = 5

# no bypassPermissions from the Kobo: a leaked token must not start fully unattended sessions
MODES = {"default", "acceptEdits", "plan", "auto"}
ANSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07]*(\x07|\x1b\\)|\x1b[()][A-Z0-9]")


# ------------------------------------------------------------------ config
def load_conf():
    try:
        with open(CONF_PATH) as f:
            c = json.load(f)
    except (OSError, ValueError):
        c = {}
    changed = False
    if not c.get("token"):
        c["token"] = secrets.token_urlsafe(24)
        changed = True
    if not c.get("port"):
        c["port"] = 8765
        changed = True
    if changed:
        os.makedirs(os.path.dirname(CONF_PATH), exist_ok=True)
        fd = os.open(CONF_PATH, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump(c, f, indent=1)
    return c


def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.168.0.1", 9))  # no packet is sent; picks the LAN interface
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


# ------------------------------------------------------------------ tmux
def tmux_sockets():
    """All tmux server sockets of this user -> list of socket paths."""
    base = os.environ.get("TMUX_TMPDIR", "/tmp")
    out = []
    for p in sorted(glob.glob(os.path.join(base, "tmux-%d" % os.getuid(), "*"))):
        try:
            if os.path.exists(p) and not os.path.isdir(p):
                out.append(p)
        except OSError:
            pass
    return out


def tmux(sock, *args, input_bytes=None, timeout=8):
    r = subprocess.run(["tmux", "-S", sock, *args], input=input_bytes, capture_output=True, timeout=timeout)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or b"").decode("utf-8", "replace").strip() or "tmux failed")
    return r.stdout.decode("utf-8", "replace")


def proc_tree_has_claude(pid, depth=0):
    """True if pid or a descendant is a Claude Code CLI process."""
    if depth > 6:
        return False
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            argv = f.read().split(b"\0")
        a0 = os.path.basename(argv[0].decode("utf-8", "replace")) if argv and argv[0] else ""
        a1 = os.path.basename(argv[1].decode("utf-8", "replace")) if len(argv) > 1 else ""
        try:
            with open("/proc/%d/comm" % pid) as f:
                comm = f.read().strip()
        except OSError:
            comm = ""
        try:
            exe = os.readlink("/proc/%d/exe" % pid)
        except OSError:
            exe = ""
        # Claude Code may rewrite its argv (process title), so also look at comm and the executable path
        if comm == "claude" or "/claude/versions/" in exe or a0 == "claude" or \
                (a0 in ("node", "bun") and a1 in ("claude", "cli.js")):
            if b"--chrome-native-host" not in argv:
                return True
        kids = []
        for t in os.listdir("/proc/%d/task" % pid):
            try:
                with open("/proc/%d/task/%s/children" % (pid, t)) as f:
                    kids += [int(x) for x in f.read().split()]
            except OSError:
                pass
        return any(proc_tree_has_claude(k, depth + 1) for k in kids)
    except (OSError, ValueError):
        return False


FMT = "\t".join(["#{session_name}", "#{window_index}.#{pane_index}", "#{pane_id}", "#{pane_current_command}",
                 "#{pane_current_path}", "#{pane_pid}", "#{session_attached}", "#{pane_width}", "#{pane_height}",
                 "#{window_activity}"])


def list_panes(all_panes=False):
    panes = []
    for sock in tmux_sockets():
        try:
            out = tmux(sock, "list-panes", "-a", "-F", FMT, timeout=4)
        except Exception:
            continue
        sname = os.path.basename(sock)
        for line in out.splitlines():
            f = line.split("\t")
            if len(f) < 10:
                continue
            is_claude = proc_tree_has_claude(int(f[5])) if f[5].isdigit() else False
            if not (is_claude or all_panes):
                continue
            panes.append({
                "id": "%s:%s" % (sname, f[2]), "socket": sname, "session": f[0], "pane": f[1],
                "command": f[3], "cwd": f[4], "project": os.path.basename(f[4].rstrip("/")) or f[4],
                "attached": f[6] != "0", "width": int(f[7] or 0), "height": int(f[8] or 0),
                "activity": int(f[9] or 0), "claude": is_claude,
            })
    panes.sort(key=lambda p: -p["activity"])
    return panes


def resolve(pid_str):
    """'<socketname>:%N' -> (socket path, pane id); only panes of this user's tmux servers."""
    if not isinstance(pid_str, str) or ":" not in pid_str:
        raise ValueError("bad pane id")
    sname, pane = pid_str.rsplit(":", 1)
    if not re.fullmatch(r"%\d+", pane):
        raise ValueError("bad pane id")
    for sock in tmux_sockets():
        if os.path.basename(sock) == sname:
            return sock, pane
    raise ValueError("no such tmux server: " + sname)


def tidy_screen(text):
    text = ANSI.sub("", text)
    # long box-drawing rules wrap badly on a narrow e-ink screen: shorten them
    lines = [re.sub(r"[─━═]{30,}", "─" * 30, l.rstrip()) for l in text.split("\n")]
    while lines and not lines[-1]:
        lines.pop()
    return "\n".join(lines)


def screen_state(text):
    tail = "\n".join(text.split("\n")[-25:])
    if re.search(r"Do you want to|❯\s*1\.\s*Yes|\b1\.\s*Yes\b", tail):
        return "asking"
    if re.search(r"esc to interrupt|Esc to interrupt", tail) or \
            re.search(r"^[·✻✽✶✳✢*] \S+… ?\(", tail, re.M):
        return "working"
    return "idle"


def capture(pid_str, lines=300):
    sock, pane = resolve(pid_str)
    lines = max(20, min(int(lines), 3000))
    out = tmux(sock, "capture-pane", "-p", "-J", "-t", pane, "-S", "-%d" % lines)
    text = tidy_screen(out)
    return {"id": pid_str, "text": text, "state": screen_state(text), "time": time.time()}


def send_text(pid_str, text, enter=True):
    sock, pane = resolve(pid_str)
    if not isinstance(text, str) or len(text) > 20000:
        raise ValueError("bad text")
    if text:
        buf = "ktcc-%d" % os.getpid()
        tmux(sock, "load-buffer", "-b", buf, "-", input_bytes=text.encode("utf-8"))
        tmux(sock, "paste-buffer", "-p", "-d", "-b", buf, "-t", pane)  # -p: bracketed paste (multi-line safe)
    if enter:
        time.sleep(0.15)
        tmux(sock, "send-keys", "-t", pane, "Enter")


def send_keys(pid_str, keys):
    sock, pane = resolve(pid_str)
    if not isinstance(keys, list) or not keys or len(keys) > 20:
        raise ValueError("bad keys")
    for k in keys:
        if k not in ALLOWED_KEYS:
            raise ValueError("key not allowed: %r" % (k,))
    for k in keys:
        tmux(sock, "send-keys", "-t", pane, k)
        time.sleep(0.05)


# ------------------------------------------------------------------ terminal grid (colour, for the Kobo terminal view)
import unicodedata
SGR = re.compile(r"\x1b\[([0-9;:]*)m")
OTHER_ESC = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-ln-~]|\x1b\][^\x07]*(\x07|\x1b\\)|\x1b[()][A-Z0-9]")
_BASE16 = ["000000", "cd3131", "0dbc79", "e5e510", "2472c8", "bc3fbc", "11a8cd", "e5e5e5",
           "666666", "f14c4c", "23d18b", "f5f543", "3b8eea", "d670d6", "29b8db", "ffffff"]


def _c256(n):
    if n < 16:
        return _BASE16[n]
    if n < 232:
        n -= 16
        v = [0, 95, 135, 175, 215, 255]
        return "%02x%02x%02x" % (v[n // 36], v[(n // 6) % 6], v[n % 6])
    g = 8 + (n - 232) * 10
    return "%02x%02x%02x" % (g, g, g)


def _sgr(params, a):
    ps = [int(x) if x.isdigit() else 0 for x in re.split(r"[;:]", params)] if params else [0]
    i = 0
    while i < len(ps):
        p = ps[i]
        if p == 0:
            a.update(fg=None, bg=None, b=0, r=0, d=0)
        elif p == 1:
            a["b"] = 1
        elif p == 2:
            a["d"] = 1
        elif p == 22:
            a["b"] = a["d"] = 0
        elif p == 7:
            a["r"] = 1
        elif p == 27:
            a["r"] = 0
        elif 30 <= p <= 37:
            a["fg"] = _BASE16[p - 30]
        elif 90 <= p <= 97:
            a["fg"] = _BASE16[p - 82]
        elif 40 <= p <= 47:
            a["bg"] = _BASE16[p - 40]
        elif 100 <= p <= 107:
            a["bg"] = _BASE16[p - 92]
        elif p == 39:
            a["fg"] = None
        elif p == 49:
            a["bg"] = None
        elif p in (38, 48) and i + 1 < len(ps):
            key = "fg" if p == 38 else "bg"
            if ps[i + 1] == 5 and i + 2 < len(ps):
                a[key] = _c256(ps[i + 2] & 255)
                i += 2
            elif ps[i + 1] == 2 and i + 4 < len(ps):
                a[key] = "%02x%02x%02x" % tuple(min(255, x) for x in ps[i + 2:i + 5])
                i += 4
        i += 1


def _cw(ch):
    if unicodedata.combining(ch):
        return 0
    return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1


def _parse_row(line):
    """one captured line -> list of cells (ch, width, attrkey) and the attr table"""
    cells = []
    a = {"fg": None, "bg": None, "b": 0, "r": 0, "d": 0}
    pos = 0
    line = OTHER_ESC.sub("", line)
    for m in list(SGR.finditer(line)) + [None]:
        end = m.start() if m else len(line)
        key = (a["fg"], a["bg"], a["b"], a["r"], a["d"])
        for ch in line[pos:end]:
            if ch < " ":
                continue
            w = _cw(ch)
            if w == 0 and cells:
                c = cells[-1]
                cells[-1] = (c[0] + ch, c[1], c[2])
                continue
            cells.append((ch, w, key))
        if m:
            _sgr(m.group(1), a)
            pos = m.end()
    return cells


DECOR = set("─━═│┃║╭╮╯╰┌┐└┘├┤┬┴┼ ▔▁")


def _wrap(cells, cols):
    # drop trailing blanks with no background
    while cells and cells[-1][0] == " " and cells[-1][2][1] is None and not cells[-1][2][3]:
        cells.pop()
    width = sum(c[1] for c in cells)
    if width <= cols:
        return [cells]
    # a too-wide line whose overflow is only box drawing (rules, frames) is cut, not wrapped
    acc, cut = 0, None
    for i, c in enumerate(cells):
        if acc + c[1] > cols:
            cut = i
            break
        acc += c[1]
    if cut is not None and all(c[0] in DECOR for c in cells[cut:]):
        return [cells[:cut]]
    out, cur, acc = [], [], 0
    for c in cells:
        if acc + c[1] > cols:
            out.append(cur)
            cur, acc = [], 0
        cur.append(c)
        acc += c[1]
    out.append(cur)
    return out


def _runs(cells):
    """cells -> [[col, text, fg, bg, flags]]; flags: 1 bold, 2 reverse, 4 dim; wide chars get their own run"""
    runs, col = [], 0
    for ch, w, k in cells:
        fl = (1 if k[2] else 0) | (2 if k[3] else 0) | (4 if k[4] else 0)
        last = runs[-1] if runs else None
        if last and w == 1 and last[5] == 1 and last[2] == k[0] and last[3] == k[1] and last[4] == fl \
                and last[0] + len(last[1]) == col:
            last[1] += ch
        else:
            runs.append([col, ch, k[0], k[1], fl, w])
        col += w
    return [r[:5] for r in runs]


def grid(pid_str, cols=80, back=0, since=""):
    sock, pane = resolve(pid_str)
    cols = max(20, min(int(cols), 300))
    back = max(0, int(back))
    info = tmux(sock, "display-message", "-p", "-t", pane,
                "#{cursor_x} #{cursor_y} #{pane_width} #{pane_height} #{cursor_flag} #{history_size} #{alternate_on}").split()
    cx, cy, pw, ph, cflag, hist, alt = [int(x) for x in info[:7]]
    back = min(back, hist)
    out = tmux(sock, "capture-pane", "-p", "-e", "-N", "-t", pane, "-S", str(-back), "-E", str(ph - 1 - back))
    lines = out.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    rows, cur = [], None
    for y, line in enumerate(lines):
        parts = _wrap(_parse_row(line), cols)
        if back == 0 and y == cy and cflag:
            acc = 0
            for j, part in enumerate(parts):
                w = sum(c[1] for c in part)
                if cx < acc + w or j == len(parts) - 1:
                    cur = [len(rows) + j, min(cx - acc, cols - 1)]
                    break
                acc += w
        for part in parts:
            rows.append(_runs(part))
    # trailing empty rows (below the prompt) are not shown
    while rows and not rows[-1] and (cur is None or cur[0] < len(rows) - 1):
        rows.pop()
    plain = "\n".join("".join(r[1] for r in row) for row in rows)
    rh = [hashlib.md5(json.dumps(r).encode()).hexdigest()[:10] for r in rows]
    h = hashlib.md5(("|".join(rh) + repr(cur) + str(back)).encode()).hexdigest()[:12]
    res = {"id": pid_str, "hash": h, "hist": hist, "alt": alt == 1, "back": back, "pw": pw, "ph": ph,
           "state": screen_state(plain), "time": time.time()}
    if since and since == h:
        res["same"] = True
        return res
    res.update(rows=rows, rh=rh, cur=cur)
    return res


def send_input(pid_str, seq):
    """seq: [{"t": literal text} | {"k": key name}] typed in order"""
    sock, pane = resolve(pid_str)
    if not isinstance(seq, list) or len(seq) > 400:
        raise ValueError("bad input")
    for it in seq:
        if "k" in it and it["k"] not in ALLOWED_KEYS:
            raise ValueError("key not allowed: %r" % (it["k"],))
        if "t" in it and (not isinstance(it["t"], str) or len(it["t"]) > 5000):
            raise ValueError("bad text")
    for it in seq:
        if it.get("t"):
            tmux(sock, "send-keys", "-t", pane, "-l", it["t"])
        elif it.get("k") in ("WheelUp", "WheelDown"):
            # tmux has no wheel key: type the SGR mouse report the app asked for (mouse tracking on)
            pw, ph, mouse, sgr = [int(x or 0) for x in tmux(sock, "display", "-p", "-t", pane,
                "#{pane_width},#{pane_height},#{mouse_any_flag},#{mouse_sgr_flag}").strip().split(",")]
            if not (mouse and sgr):  # the app doesn't listen to the mouse: the report would be typed as text
                tmux(sock, "send-keys", "-t", pane, "PageUp" if it["k"] == "WheelUp" else "PageDown")
                continue
            btn = 64 if it["k"] == "WheelUp" else 65
            n = max(1, min(30, int(it.get("n") or WHEEL_NOTCHES)))
            ev = "\x1b[<%d;%d;%dM" % (btn, max(1, pw // 2), max(1, ph // 2))
            tmux(sock, "send-keys", "-t", pane, "-l", ev * n)
        elif it.get("k"):
            tmux(sock, "send-keys", "-t", pane, it["k"])


# ------------------------------------------------------------------ live view
# While the Kobo watches a session its tmux window takes the size of the Kobo's screen (so the app
# fills it and nothing wraps); the old size comes back shortly after the Kobo leaves.
VIEW_LOCK = threading.Lock()
VIEWS = {}  # (sock, window id) -> {"n": open streams, "orig": (w, h, window-size option), "timer": Timer | None}
VIEW_LINGER = 6.0      # s: a reconnect within this time keeps the size (no resize flicker)
STREAM_POLL = 0.1      # s between looks at the pane
STREAM_MIN_GAP = 0.3   # s between two frames: about what the e-ink screen can follow
STREAM_PING = 8.0      # s: an empty line, so both ends notice a dead connection


def view_open(sock, pane, cols, rows):
    """-> key for view_close, or None when the window can't be resized (split into several panes)"""
    win, n, w, h = tmux(sock, "display-message", "-p", "-t", pane,
                        "#{window_id} #{window_panes} #{window_width} #{window_height}").split()
    if n != "1":
        return None
    key = (sock, win)
    with VIEW_LOCK:
        v = VIEWS.get(key)
        if v is None:
            opt = tmux(sock, "show-options", "-wqv", "-t", win, "window-size").strip()
            v = VIEWS[key] = {"n": 0, "orig": (w, h, opt), "timer": None}
        if v["timer"]:
            v["timer"].cancel()
            v["timer"] = None
        v["n"] += 1
        try:
            if (int(w), int(h)) != (cols, rows):
                tmux(sock, "resize-window", "-t", win, "-x", str(cols), "-y", str(rows))
        except (RuntimeError, subprocess.SubprocessError):
            pass
    return key


def _view_restore(key):  # VIEW_LOCK held
    v = VIEWS.pop(key, None)
    if not v:
        return
    sock, win = key
    w, h, opt = v["orig"]
    try:
        tmux(sock, "resize-window", "-t", win, "-x", w, "-y", h)
        # resize-window pins the size ("manual"): undo that, so a terminal tab showing it fits again
        if opt:
            tmux(sock, "set-option", "-w", "-t", win, "window-size", opt)
        else:
            tmux(sock, "set-option", "-wu", "-t", win, "window-size")
    except (RuntimeError, subprocess.SubprocessError):
        pass  # the session ended


def view_close(key):
    if key is None:
        return

    def later():
        with VIEW_LOCK:
            v = VIEWS.get(key)
            if v and v["n"] <= 0 and v["timer"] is me:
                _view_restore(key)
    with VIEW_LOCK:
        v = VIEWS.get(key)
        if not v:
            return
        v["n"] -= 1
        if v["n"] <= 0:
            me = v["timer"] = threading.Timer(VIEW_LINGER, later)
            me.daemon = True
            me.start()


def views_restore_all():
    with VIEW_LOCK:
        for key in list(VIEWS):
            _view_restore(key)


def stream(conn, write, pid_str, cols, rows, back):
    """Push the pane to the Kobo as it changes: one JSON object per line, an empty line as a ping.
    Same fields as grid(), but a row the Kobo already has (same hash in the previous frame) is 0."""
    sock, pane = resolve(pid_str)
    cols, rows, back = max(20, min(int(cols), 300)), max(8, min(int(rows), 200)), max(0, int(back))
    key = view_open(sock, pane, cols, rows)
    try:
        if key:
            time.sleep(0.15)  # let the app redraw at the new size
        last, state, have, hist0, sent = "", None, set(), None, time.time()
        while True:
            g = grid(pid_str, cols, back, last)
            if hist0 is not None and back > 0 and g["hist"] > hist0:
                # scrolled back: stay on the same lines while new output pushes them up
                back += g["hist"] - hist0
                hist0 = g["hist"]
                continue
            hist0 = g["hist"]
            now = time.time()
            wait = STREAM_POLL
            if not g.get("same") or g["state"] != state:
                last, state = g["hash"], g["state"]
                if not g.get("same"):
                    g["rows"] = [0 if h in have else r for r, h in zip(g["rows"], g["rh"])]
                    have = set(g["rh"])
                write(json.dumps(g, separators=(",", ":")).encode("utf-8") + b"\n")
                sent, wait = now, STREAM_MIN_GAP
            elif now - sent > STREAM_PING:
                write(b"\n")
                sent = now
            # the Kobo never sends anything here: readable means it hung up
            if select.select([conn], [], [], wait)[0]:
                return
    finally:
        view_close(key)


# ------------------------------------------------------------------ projects / transcripts
def projects(limit=40):
    """Recent Claude Code project folders (from ~/.claude/projects/*/*.jsonl 'cwd' fields)."""
    seen = {}
    for d in glob.glob(os.path.join(PROJECTS, "*")):
        files = glob.glob(os.path.join(d, "*.jsonl"))
        if not files:
            continue
        newest = max(files, key=lambda p: os.path.getmtime(p))
        cwd = None
        try:
            with open(newest, encoding="utf-8", errors="replace") as f:
                for i, line in enumerate(f):
                    if i > 50:
                        break
                    m = re.search(r'"cwd":"((?:[^"\\]|\\.)*)"', line)
                    if m:
                        cwd = json.loads('"%s"' % m.group(1))
                        break
        except OSError:
            pass
        if cwd and os.path.isdir(cwd):
            t = os.path.getmtime(newest)
            if cwd not in seen or seen[cwd] < t:
                seen[cwd] = t
    out = [{"cwd": c, "name": os.path.basename(c.rstrip("/")) or c, "time": t} for c, t in seen.items()]
    out.sort(key=lambda p: -p["time"])
    return out[:limit]


def new_session(cwd, prompt="", mode="default", resume=False):
    cwd = os.path.realpath(os.path.expanduser(cwd or "~"))
    if not os.path.isdir(cwd):
        raise ValueError("no such folder: " + cwd)
    if mode not in MODES:
        raise ValueError("bad mode")
    exe = shutil.which("claude") or os.path.expanduser("~/.local/bin/claude")
    cmd = [exe]
    if mode != "default":
        cmd += ["--permission-mode", mode]
    if resume:
        cmd += ["--continue"]
    if prompt:
        # never let the first message be read as a claude option (e.g. a permission bypass)
        if prompt.lstrip().startswith("-"):
            raise ValueError("the first message can't start with '-'")
        cmd += ["--", prompt]
    name = "kobo-%s-%d" % (re.sub(r"[^A-Za-z0-9_-]", "", os.path.basename(cwd))[:20] or "cc", int(time.time()) % 100000)
    # 80 columns: readable on the Kobo without horizontal wrapping
    own_server_conf()
    subprocess.run(TMUX_SPAWN + ["tmux", "-L", OWN_SOCKET, "-f", TMUX_CONF, "new-session", "-d", "-s", name, "-x", "80", "-y", "60",
                    "-c", cwd, " ".join(shlex.quote(c) for c in cmd) +
                    "; echo; echo '[claude exited - press Enter to close]'; read _"],
                   check=True, capture_output=True, timeout=10)
    sock = [s for s in tmux_sockets() if os.path.basename(s) == OWN_SOCKET][0]
    pane = tmux(sock, "list-panes", "-t", name, "-F", "#{pane_id}").split()[0]
    return {"id": "%s:%s" % (OWN_SOCKET, pane), "session": name}


def kill_session(pid_str):
    sock, pane = resolve(pid_str)
    if os.path.basename(sock) != OWN_SOCKET:
        raise ValueError("only sessions started from the Kobo can be closed here")
    tmux(sock, "kill-pane", "-t", pane)


# ------------------------------------------------------------------ sessions outside tmux
# A Claude Code started in a plain terminal tab can't be read or typed into from here. It can be taken
# over: stop it, then resume the same conversation (claude --resume <id>) in a tmux pane we control.
# Start our tmux server in its own systemd scope: otherwise it lives in cc-bridge.service's
# cgroup and restarting the bridge kills every Kobo-driven Claude session with it.
TMUX_SPAWN = (["systemd-run", "--user", "--scope", "--quiet", "--collect", "--slice", "app-kobo_tmux.slice"]
              if shutil.which("systemd-run") else [])
TMUX_CONF = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cc-tmux.conf")
SESSIONS = os.path.expanduser("~/.claude/sessions")


def _ppid(pid):
    with open("/proc/%d/stat" % pid) as f:
        return int(f.read().rsplit(")", 1)[1].split()[1])


def _under_tmux(pid):
    for _ in range(40):
        try:
            pid = _ppid(pid)
            with open("/proc/%d/comm" % pid) as f:
                if f.read().startswith("tmux"):
                    return True
        except (OSError, ValueError, IndexError):
            return False
        if pid <= 1:
            return False
    return False


def loose_sessions():
    """Interactive Claude Code processes in a terminal tab, not in tmux."""
    out = []
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        pid = int(d)
        try:
            with open("/proc/%d/comm" % pid) as f:
                if f.read().strip() != "claude":
                    continue
            if os.stat("/proc/%d" % pid).st_uid != os.getuid():
                continue
            tty = os.readlink("/proc/%d/fd/0" % pid)
        except OSError:
            continue
        if not tty.startswith("/dev/pts/") or _under_tmux(pid):
            continue
        try:
            with open(os.path.join(SESSIONS, "%d.json" % pid)) as f:
                info = json.load(f)
        except (OSError, ValueError):
            continue
        if info.get("kind") != "interactive" or not info.get("sessionId"):
            continue
        cwd = info.get("cwd") or ""
        out.append({"pid": pid, "tty": tty, "cwd": cwd, "project": os.path.basename(cwd.rstrip("/")) or cwd,
                    "name": info.get("name") or "", "status": info.get("status") or "",
                    "activity": int((info.get("updatedAt") or 0) / 1000)})
    out.sort(key=lambda p: -p["activity"])
    return out


def own_server_conf():
    """-f only counts when the server starts; re-source so a running server gets the colours too."""
    subprocess.run(TMUX_SPAWN + ["tmux", "-L", OWN_SOCKET, "-f", TMUX_CONF, "start-server", ";", "source-file", TMUX_CONF],
                   capture_output=True, timeout=5)


def takeover(pid):
    """Stop a terminal-tab session and resume it in tmux (-L kobo). -> {"id", "session"}"""
    pid = int(pid)
    s = [x for x in loose_sessions() if x["pid"] == pid]
    if not s:
        raise ValueError("that session isn't running outside tmux any more")
    s = s[0]
    with open(os.path.join(SESSIONS, "%d.json" % pid)) as f:
        sid = json.load(f)["sessionId"]
    if not re.fullmatch(r"[0-9a-fA-F-]{8,64}", sid):
        raise ValueError("odd session id")
    os.kill(pid, 15)
    for _ in range(60):
        time.sleep(0.1)
        if not os.path.exists("/proc/%d" % pid):
            break
    else:
        raise RuntimeError("Claude in that tab didn't stop (still busy?). Try again in a moment.")
    exe = shutil.which("claude") or os.path.expanduser("~/.local/bin/claude")
    name = "tab-%s-%d" % (re.sub(r"[^A-Za-z0-9_-]", "", s["project"])[:20] or "cc", pid)
    cwd = s["cwd"] if os.path.isdir(s["cwd"]) else os.path.expanduser("~")
    own_server_conf()
    subprocess.run(TMUX_SPAWN + ["tmux", "-L", OWN_SOCKET, "-f", TMUX_CONF, "new-session", "-d", "-s", name, "-x", "80", "-y", "60",
                    "-c", cwd, "%s --resume %s; echo; echo '[claude exited - press Enter to close]'; read _"
                    % (shlex.quote(exe), sid)], check=True, capture_output=True, timeout=10)
    try:  # leave a note in the old tab (output only)
        with open(s["tty"], "w") as t:
            t.write("\r\n[this Claude session moved to tmux for the Kobo. Back here: tmux -L %s attach -t %s]\r\n"
                    % (OWN_SOCKET, name))
    except OSError:
        pass
    sock = [x for x in tmux_sockets() if os.path.basename(x) == OWN_SOCKET][0]
    pane = tmux(sock, "list-panes", "-t", name, "-F", "#{pane_id}").split()[0]
    return {"id": "%s:%s" % (OWN_SOCKET, pane), "session": name}


# ------------------------------------------------------------------ OTA updates for the Kobo
# Read-only: publishes this checkout's app plugins and launcher list. Device paths are relative to
# the KOReader dir ("plugins/...") or the launcher dir ("kobotools/apps.txt").
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_ota_hash = {}  # full path -> (mtime_ns, size, sha1)


def ota_files():
    apps = os.path.join(REPO, "apps")
    out = {}
    for d in sorted(os.listdir(apps)):
        root = os.path.join(apps, d)
        if not re.fullmatch(r"kt_[a-z0-9]+\.koplugin", d) or os.path.islink(root) or not os.path.isdir(root):
            continue
        for dp, dns, fns in os.walk(root):
            dns[:] = [x for x in dns if not x.startswith(".") and x != "__pycache__" and not os.path.islink(os.path.join(dp, x))]
            for fn in fns:
                full = os.path.join(dp, fn)
                if fn.startswith(".") or fn.endswith(".pyc") or os.path.islink(full):
                    continue
                rel = os.path.relpath(full, apps).replace(os.sep, "/")
                if re.fullmatch(r"kt_[a-z0-9]+\.koplugin(/[A-Za-z0-9_.+-]+)+", rel):
                    out["plugins/" + rel] = full
    out["kobotools/apps.txt"] = os.path.join(REPO, "apps.txt")
    return out


def ota_manifest():
    if OTA_REF:
        return ref_manifest()
    files = {}
    for dev, full in ota_files().items():
        st = os.stat(full)
        c = _ota_hash.get(full)
        if not c or c[0] != st.st_mtime_ns or c[1] != st.st_size:
            with open(full, "rb") as f:
                c = (st.st_mtime_ns, st.st_size, hashlib.sha1(f.read()).hexdigest())
            _ota_hash[full] = c
        files[dev] = {"sha1": c[2], "size": c[1]}
    ver = hashlib.sha1(json.dumps(files, sort_keys=True).encode()).hexdigest()[:12]
    return {"version": ver, "files": files}


# ------------------------------------------------------------------ claude.ai sign-in for the Kobo
# The Kobo's Claude app (claude.ai in Chromium) can't sign in with Google ("browser not secure"): it takes
# this PC's claude.ai cookies instead, read from the newest signed-in browser by tools/kobo-cookies.py.
def claude_cookies():
    import importlib.util
    try:
        spec = importlib.util.spec_from_file_location(
            "kobo_cookies", os.path.join(os.path.dirname(os.path.abspath(__file__)), "kobo-cookies.py"))
        kc = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(kc)
        got = kc.newest_login("claude")
    except Exception as e:  # keyring locked, browser DB missing, ...
        return {"ok": False, "error": "couldn't read the PC's browser cookies: %s" % e}
    if not got:
        return {"ok": False, "error": "No browser on the PC is signed in to claude.ai. Sign in there first."}
    src, cookies = got
    print("claude: sent the claude.ai sign-in from %s" % src, flush=True)
    return {"ok": True, "source": src, "cookies": kc.claude_json(cookies)}


# ------------------------------------------------------------------ claude.ai on the PC, driven from the Kobo
# Cloudflare stops claude.ai in the Kobo's Chromium, so the Kobo's Claude app can run its browser here instead: a
# hidden Brave on its own virtual screen (Xvfb), started when the Kobo connects and closed after CLAUDEPC_IDLE
# seconds with no Kobo attached. The Kobo's DevTools messages (NUL-separated JSON, Chromium's
# --remote-debugging-pipe format) pass straight through GET /api/claudepc/pipe.
CLAUDEPC_IDLE = 300
CLAUDEPC_PROFILE = os.path.expanduser("~/.cache/kobotools/claude-brave")
CLAUDEPC_BRAVES = ["brave-browser", "brave", "google-chrome", "chromium-browser", "chromium"]
_BRIDGE_ID = 1000000000  # ids the bridge uses itself; their answers never go to the Kobo


class ClaudePC:
    def __init__(self):
        self.lock = threading.RLock()
        self.proc = self.xvfb = None
        self.to_b = self.from_b = None
        self.client = None
        self.last_use = time.time()
        self.next_id = _BRIDGE_ID
        self.waiting = {}
        threading.Thread(target=self._idle_loop, daemon=True).start()

    def alive(self):
        return self.proc is not None and self.proc.poll() is None

    def _start(self):
        exe = next((shutil.which(b) for b in CLAUDEPC_BRAVES if shutil.which(b)), None)
        if not exe:
            raise RuntimeError("no Brave or Chrome on this PC")
        if not shutil.which("Xvfb"):
            raise RuntimeError("Xvfb is not installed (sudo apt install xvfb)")
        # only Brave may use this screen: a private MIT cookie (any program could watch or type otherwise)
        os.makedirs(CLAUDEPC_PROFILE, exist_ok=True)
        self.xauth = os.path.join(os.path.dirname(CLAUDEPC_PROFILE), "claude-brave.xauth")
        fd = os.open(self.xauth, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        os.close(fd)
        os.chmod(self.xauth, 0o600)
        cookie = secrets.token_hex(16)
        subprocess.run(["xauth", "-f", self.xauth, "add", ":0", "MIT-MAGIC-COOKIE-1", cookie], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.xvfb = subprocess.Popen(["Xvfb", "-displayfd", "1", "-auth", self.xauth, "-screen", "0", "1280x1600x24",
                                      "-nolisten", "tcp"],
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True)
        disp = self.xvfb.stdout.readline().decode().strip()
        if not disp.isdigit():
            self._stop()
            raise RuntimeError("Xvfb didn't start")
        os.makedirs(CLAUDEPC_PROFILE, exist_ok=True)
        b_in_r, b_in_w = os.pipe()    # bridge -> browser (its fd 3)
        b_out_r, b_out_w = os.pipe()  # browser -> bridge (its fd 4)

        def child():  # (close_fds=False: subprocess would close fds 3/4 again after this)
            os.dup2(b_in_r, 3)
            os.dup2(b_out_w, 4)
            for fd in (b_in_r, b_in_w, b_out_r, b_out_w):
                if fd > 4:
                    os.close(fd)
        env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "XDG_SESSION_TYPE")}
        env["DISPLAY"] = ":" + disp  # the hidden screen, never the desktop's
        subprocess.run(["xauth", "-f", self.xauth, "add", ":" + disp, "MIT-MAGIC-COOKIE-1", cookie], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        env["XAUTHORITY"] = self.xauth
        self.proc = subprocess.Popen(
            [exe, "--ozone-platform=x11", "--remote-debugging-pipe", "--user-data-dir=" + CLAUDEPC_PROFILE, "--no-first-run",
             "--no-default-browser-check", "--password-store=basic", "--window-size=1072,1448",
             "--window-position=0,0", "about:blank"],
            env=env, preexec_fn=child, close_fds=False, stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        os.close(b_in_r)
        os.close(b_out_w)
        self.to_b, self.from_b = b_in_w, b_out_r
        threading.Thread(target=self._read_loop, args=(self.proc, b_out_r), daemon=True).start()
        print("claudepc: started %s on :%s" % (os.path.basename(exe), disp), flush=True)

    def _stop(self):
        for p in (self.proc, self.xvfb):
            if p and p.poll() is None:
                try:
                    os.killpg(p.pid, 15)
                    p.wait(5)
                except Exception:
                    try:
                        os.killpg(p.pid, 9)
                    except Exception:
                        pass
        for fd in (self.to_b,):
            if fd is not None:
                try:
                    os.close(fd)
                except OSError:
                    pass
        self.proc = self.xvfb = self.to_b = None

    def _read_loop(self, proc, fd):
        buf = b""
        while True:
            try:
                data = os.read(fd, 262144)
            except OSError:
                data = b""
            if not data:
                break
            buf += data
            *msgs, buf = buf.split(b"\0")
            for m in msgs:
                if m.startswith(b'{"id":') and int(re.match(rb'\{"id":(\d+)', m).group(1)) >= _BRIDGE_ID:
                    cb = self.waiting.pop(int(re.match(rb'\{"id":(\d+)', m).group(1)), None)
                    if cb:
                        try:
                            cb(json.loads(m))
                        except Exception:
                            pass
                    continue
                c = self.client
                if c:
                    try:
                        c.sendall(m + b"\0")
                    except OSError:
                        pass
        try:
            os.close(fd)
        except OSError:
            pass
        with self.lock:
            if self.proc is proc:
                print("claudepc: browser exited", flush=True)
                self._stop()
                c = self.client
                if c:
                    try:
                        c.shutdown(socket.SHUT_RDWR)
                    except OSError:
                        pass

    def _write(self, data):
        fd = self.to_b
        if fd is None:
            raise OSError("browser not running")
        while data:
            n = os.write(fd, data)
            data = data[n:]

    def _send(self, method, params=None, cb=None):
        with self.lock:
            self.next_id += 1
            mid = self.next_id
            if cb:
                self.waiting[mid] = cb
            self._write(json.dumps({"id": mid, "method": method, "params": params or {}}).encode() + b"\0")

    def _detach_all(self):
        """A new Kobo session starts clean: drop the old one's page sessions (the pages stay open)."""
        def got(res):
            for t in (res.get("result") or {}).get("targetInfos", []):
                if t.get("attached") and t.get("type") == "page":
                    try:
                        self._send("Target.detachFromTarget", {"targetId": t["targetId"]})
                    except OSError:
                        pass
        try:
            self._send("Target.getTargets", {}, got)
        except OSError:
            pass

    def attach(self, sock):
        """Relay one Kobo connection until it closes."""
        with self.lock:
            if not self.alive():
                self._stop()
                self._start()
            old, self.client = self.client, sock
            if old:
                try:
                    old.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
            self._detach_all()
        print("claudepc: Kobo attached", flush=True)
        try:
            while True:
                data = sock.recv(262144)
                if not data:
                    break
                with self.lock:
                    self._write(data)
                self.last_use = time.time()
        except OSError:
            pass
        finally:
            with self.lock:
                if self.client is sock:
                    self.client = None
                    self._detach_all()
                self.last_use = time.time()
            print("claudepc: Kobo detached", flush=True)

    def close(self):
        with self.lock:
            self._stop()

    def _idle_loop(self):
        while True:
            time.sleep(20)
            with self.lock:
                if self.alive() and self.client is None and time.time() - self.last_use > CLAUDEPC_IDLE:
                    print("claudepc: idle, closing the browser", flush=True)
                    self._stop()


_claudepc = None


def claudepc():
    global _claudepc
    if _claudepc is None:
        _claudepc = ClaudePC()
        import atexit
        atexit.register(_claudepc.close)  # its Brave and Xvfb run in their own sessions: stop them with the bridge
    return _claudepc


# ------------------------------------------------------------------ OTA from a git ref (--ota-ref)
# The same files as ota_files(), read from a commit instead of the working tree. A remote-tracking ref
# (origin/<branch>) is fetched before a manifest, at most every OTA_FETCH_EVERY seconds; a file request
# never fetches, so it is served from the commit the Kobo's manifest came from.
OTA_REF = None
OTA_FETCH_EVERY = 60
_ref = {"t": 0.0, "commit": None, "files": {}, "fetch_error": ""}
_ref_lock = threading.Lock()
_blob_info = {}  # git blob id -> (size, sha1 of the content)


def git(*args, timeout=90):
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")  # never hang on a password prompt
    r = subprocess.run(["git", "-C", REPO] + list(args), capture_output=True, timeout=timeout, env=env)
    if r.returncode != 0:
        raise RuntimeError("git %s: %s" % (args[0], r.stderr.decode("utf-8", "replace").strip()[-300:]))
    return r.stdout


def _ref_fetch():
    remote, _, branch = OTA_REF.partition("/")
    if not branch or remote not in git("remote").decode().split():
        return  # a local branch, tag or commit: nothing to fetch
    try:
        git("fetch", "--quiet", remote, "+refs/heads/%s:refs/remotes/%s/%s" % (branch, remote, branch))
        _ref["fetch_error"] = ""
    except (RuntimeError, subprocess.SubprocessError) as e:
        _ref["fetch_error"] = str(e)  # keep serving the last commit we have
        sys.stderr.write("ota: fetch failed: %s\n" % e)


def ref_files(fetch=True):
    """device path -> git blob id, for OTA_REF; fetches first when fetch and the last fetch is old."""
    with _ref_lock:
        if fetch and time.time() - _ref["t"] >= OTA_FETCH_EVERY:
            _ref["t"] = time.time()
            _ref_fetch()
        if fetch or _ref["commit"] is None:
            commit = git("rev-parse", "--verify", "--quiet", OTA_REF + "^{commit}").decode().strip()
            if commit != _ref["commit"]:
                files = {}
                for ent in git("ls-tree", "-r", "-z", "--full-tree", commit, "--", "apps", "apps.txt").split(b"\0"):
                    if not ent:
                        continue
                    meta, _, path = ent.decode("utf-8", "replace").partition("\t")
                    mode, typ, oid = meta.split()
                    if typ != "blob" or mode not in ("100644", "100755"):
                        continue  # symlinks and submodules are never published
                    if path == "apps.txt":
                        files["kobotools/apps.txt"] = oid
                        continue
                    rel = path[len("apps/"):]
                    parts = rel.split("/")
                    if any(x.startswith(".") or x == "__pycache__" for x in parts) or rel.endswith(".pyc"):
                        continue
                    if re.fullmatch(r"kt_[a-z0-9]+\.koplugin(/[A-Za-z0-9_.+-]+)+", rel):
                        files["plugins/" + rel] = oid
                _ref["commit"], _ref["files"] = commit, files
                print("ota: serving %s @ %s (%d files)" % (OTA_REF, commit[:7], len(files)), flush=True)
        return _ref["commit"], _ref["files"]


def ref_blob(oid):
    return git("cat-file", "blob", oid)


def _hash_blobs(oids):
    """Fill _blob_info for many blobs with one `git cat-file --batch` (a git process per file is far too slow)."""
    oids = sorted(set(o for o in oids if o not in _blob_info))
    if not oids:
        return
    p = subprocess.Popen(["git", "-C", REPO, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, env=dict(os.environ, GIT_TERMINAL_PROMPT="0"))
    feeder = threading.Thread(target=lambda: (p.stdin.write("".join(o + "\n" for o in oids).encode()), p.stdin.close()))
    feeder.start()
    try:
        for oid in oids:
            head = p.stdout.readline().split()
            if len(head) != 3 or head[1] != b"blob":
                raise RuntimeError("git cat-file: unexpected answer for " + oid)
            size = int(head[2])
            data = p.stdout.read(size)
            p.stdout.read(1)  # the newline after each object
            _blob_info[oid] = (size, hashlib.sha1(data).hexdigest())
    finally:
        feeder.join()
        p.stdout.close()
        p.wait()


def ref_manifest():
    commit, refs = ref_files(fetch=True)
    _hash_blobs(refs.values())
    files = {}
    for dev, oid in refs.items():
        info = _blob_info[oid]
        files[dev] = {"sha1": info[1], "size": info[0]}
    ver = hashlib.sha1(json.dumps(files, sort_keys=True).encode()).hexdigest()[:12]
    m = {"version": ver, "files": files, "source": "%s @ %s" % (OTA_REF, commit[:7])}
    if _ref["fetch_error"]:
        m["warning"] = "couldn't reach GitHub, serving the last fetched commit"
    return m


# ------------------------------------------------------------------ link: PC -> Kobo requests
# The kt_link plugin on the Kobo polls for queued jobs and posts the answers. Jobs can only be queued
# from this PC (127.0.0.1); the Kobo side only performs read-only operations.
_link = {"jobs": [], "results": {}, "seen": 0.0, "info": {}, "next": 1}
_link_cv = threading.Condition()


def link_enqueue(op, args):
    if op not in ("info", "ls", "read", "shot"):
        raise ValueError("unknown op")
    with _link_cv:
        jid = _link["next"]
        _link["next"] += 1
        _link["jobs"].append({"id": jid, "op": op, "args": args or {}})
        _link_cv.notify_all()
    return jid


def link_poll(info, wait=20.0):
    # long poll: the Kobo waits here (up to `wait` s) until a job is queued
    with _link_cv:
        _link["seen"] = time.time()
        if info:
            _link["info"] = info
        end = time.time() + wait
        while not _link["jobs"] and time.time() < end:
            _link_cv.wait(end - time.time())
        jobs, _link["jobs"] = _link["jobs"], []
        return jobs


def link_result(res):
    with _link_cv:
        _link["results"][int(res.get("id", 0))] = res
        _link_cv.notify_all()


def link_wait(jid, timeout):
    with _link_cv:
        end = time.time() + timeout
        while jid not in _link["results"] and time.time() < end:
            _link_cv.wait(end - time.time())
        return _link["results"].pop(jid, None)


# ------------------------------------------------------------------ video: frames for the Kobo
# The Kobo can't decode Reddit's H.264 video itself; ffmpeg here turns a v.redd.it stream into
# screen-sized JPEG frames that Old Reddit shows in sequence (no sound). Only v.redd.it URLs.
VIDEO_DIR = "/tmp/kobo-video"
_videos = {}  # id -> {"proc", "dir", "t", "fps"}
_video_lock = threading.Lock()
VIDEO_URL = re.compile(r"^https://v\.redd\.it/[A-Za-z0-9]+/[A-Za-z0-9_.]+\.(m3u8|mpd|mp4)(\?[A-Za-z0-9%=&_.,-]*)?$")


def video_gc():
    now = time.time()
    for vid, v in list(_videos.items()):
        if now - v["t"] > 1800:
            if v["proc"].poll() is None:
                v["proc"].kill()
            shutil.rmtree(v["dir"], ignore_errors=True)
            del _videos[vid]


def video_start(url, fps, width):
    if not VIDEO_URL.match(url or ""):
        raise ValueError("only v.redd.it video URLs")
    fps = max(1, min(int(fps or 3), 8))
    width = max(320, min(int(width or 1072), 1448))
    with _video_lock:
        video_gc()
        if len([v for v in _videos.values() if v["proc"].poll() is None]) >= 2:
            raise ValueError("two videos are already being prepared; wait a moment")
        vid = secrets.token_hex(6)
        d = os.path.join(VIDEO_DIR, vid)
        os.makedirs(d, exist_ok=True)
        proc = subprocess.Popen(
            ["ffmpeg", "-nostdin", "-loglevel", "error", "-protocol_whitelist", "https,tls,tcp,crypto,http",
             "-i", url, "-t", "600", "-an", "-vf", "fps=%d,scale='min(%d,iw)':-2" % (fps, width),
             "-q:v", "5", os.path.join(d, "%05d.jpg")],
            stdout=subprocess.DEVNULL, stderr=open(os.path.join(d, "ffmpeg.log"), "w"))
        _videos[vid] = {"proc": proc, "dir": d, "t": time.time(), "fps": fps}
    return {"id": vid, "fps": fps}


def video_frame(vid, n):
    v = _videos.get(vid or "")
    if not v:
        return 404, None, {"error": "no such video"}
    v["t"] = time.time()
    path = os.path.join(v["dir"], "%05d.jpg" % int(n))
    nxt = os.path.join(v["dir"], "%05d.jpg" % (int(n) + 1))
    done = v["proc"].poll() is not None
    # a frame is complete once the next one exists or ffmpeg has finished
    if os.path.exists(path) and (done or os.path.exists(nxt)):
        with open(path, "rb") as f:
            return 200, f.read(), None
    if done:
        count = len([x for x in os.listdir(v["dir"]) if x.endswith(".jpg")])
        err = ""
        try:
            err = open(os.path.join(v["dir"], "ffmpeg.log")).read()[-300:]
        except OSError:
            pass
        return 410, None, {"done": True, "count": count, "error": err if count == 0 else ""}
    return 202, None, {"wait": True}


# ------------------------------------------------------------------ YouTube for the Kobo: fetch + transcode here
# The Kobo's Native engine (ktvdec) plays a YouTube stream fastest when it is already in the shape the panel
# needs: exact player size (no scaling), H.264 Constrained Baseline without B-frames or deblocking (cheapest
# decode), ~10 fps (the e-ink panel shows ~8). The PC does that work: yt-dlp (installed by the user on this PC,
# never bundled) finds the stream addresses, ffmpeg reads them and writes a fragmented MP4 (video) and an M4A
# (AAC sound) that the Kobo plays while they are still being written.
#   POST /api/yt/start  {"id": "<11-char id or YouTube URL>", "w": 1072, "h": 604, "fps": 10, "t": 0, "grey": 0,
#        "sound": 1, "wait": 1, "format": "mp4", "cc": "en", "replaces": "<sid>"}  (token required)
#        -> {"sid", "state", "video": "/api/yt/s/<sid>/v.mp4", "audio": ".../a.m4a" | null, "start", "duration",
#            "format", "cc": ".../cc.vtt" | null, "cc_state", "cc_lang", "cc_auto", "replaced"}
#        wait=0 answers at once, before yt-dlp has found the streams (the stream requests wait for them;
#        a.m4a answers 404 if the video turns out to have no sound; "duration" and "cc" are null until then).
#        format "ktvr-bw": the picture as a panel-ready 1-bit KTVR stream (tools/ktv-prerender.py, needs numpy;
#        video path ends in v.ktvr, fps defaults to 8; ktvdec plays it by the .ktvr name).
#        cc: caption language wanted ("en", "pt-BR"): the track is fetched as soon as yt-dlp has answered.
#        replaces: the session this start takes over (the Kobo seeked or changed size): its ffmpeg / yt-dlp are
#        stopped at once unless another session uses the same transcode. Without it, a new transcode from the
#        middle still stops older from-the-middle transcodes of the same video and size.
#   POST /api/yt/stop   {"sid"}  (token required) -> {"ok", "stopped"}: the Kobo closed the video; the PC stops
#        working on it at once (when no other session uses the same transcode)
#   GET  /api/yt/status?sid=   (token required) -> the same fields as start + "done_s", "bytes", "error"
#   GET  /api/yt/s/<sid>/v.mp4 | v.ktvr | a.m4a   no token: the random sid is the key (so the token never sits in
#        a player's URL or the Kobo's process list); while the file grows it is sent as it is written,
#        unseekable; once finished it is served with Range (seekable). Sessions expire 30 min after their last use.
#   GET  /api/yt/s/<sid>/cc.vtt[?lang=xx]   the caption track as WebVTT (YouTube's rolling automatic captions
#        cleaned: tags removed, 10 ms repeat cues dropped, repeats merged); 404 when the video has none.
#        Language pick: the video's own subtitles in that language, then YouTube's automatic captions (original
#        speech), then automatic translation, then the first subtitle track it has.
# Finished transcodes are kept in ~/.cache/kobotools/yt (newest kept, "yt_cache_mb" in the config, default 4000).
# yt-dlp's answers are kept in memory for later starts of the same video (a seek) until 10 min before the
# stream addresses expire (YouTube's expire=, about 6 h; at most 4 h), so a seek does not wait for yt-dlp again.
YT_DIR = os.path.expanduser("~/.cache/kobotools/yt")
YT_ID = re.compile(r"^[A-Za-z0-9_-]{11}$")
YT_URL = re.compile(r"^https?://(?:(?:www|m|music)\.)?(?:youtube\.com/(?:watch\?(?:[^#]*&)?v=|shorts/|live/|embed/)|"
                    r"youtu\.be/)([A-Za-z0-9_-]{11})(?:[?&#/].*)?$")
YT_SID = re.compile(r"^/api/yt/s/([A-Za-z0-9_-]{16,64})/(v\.mp4|v\.ktvr|a\.m4a|cc\.vtt)$")
YT_LANG = re.compile(r"^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{1,8})?$")
YT_FORMATS = ("mp4", "ktvr-bw")
YT_RUNNING = ("resolving", "transcoding")
YT_INFO_TTL = 4 * 3600
YT_PRERENDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ktv-prerender.py")
_yt = {}       # sid -> session {"job", "t", "fs"}
_yt_jobs = {}  # key -> job
_yt_info = {}  # (video id, yt-dlp format) -> (valid until, yt-dlp's answer, trimmed)
_yt_lock = threading.Lock()


class YtStopped(Exception):
    pass


def yt_id(s):
    s = (s or "").strip()
    if YT_ID.match(s):
        return s
    m = YT_URL.match(s)
    if not m:
        raise ValueError("not a YouTube video id or URL")
    return m.group(1)


def yt_tools():
    """(yt-dlp, ffmpeg) paths; KT_YTDLP / KT_FFMPEG override them (tests)."""
    return (shutil.which(os.environ.get("KT_YTDLP", "yt-dlp")), shutil.which(os.environ.get("KT_FFMPEG", "ffmpeg")))


def yt_profile(b):
    fmt = b.get("format") or "mp4"
    if fmt not in YT_FORMATS:
        raise ValueError("format: mp4 or ktvr-bw")
    w = max(160, min(int(b.get("w") or 1072), 1920)) // 2 * 2
    h = max(90, min(int(b.get("h") or 604), 1920)) // 2 * 2
    fps = max(1, min(int(b.get("fps") or (8 if fmt == "ktvr-bw" else 10)), 30))
    t = max(0.0, min(float(b.get("t") or 0), 36000.0))
    cc = str(b.get("cc") or "")
    if cc and not YT_LANG.match(cc):
        raise ValueError("cc: a language code like en or pt-BR")
    return {"w": w, "h": h, "fps": fps, "grey": 1 if b.get("grey") and fmt == "mp4" else 0, "t": round(t, 1),
            "sound": 0 if b.get("sound") in (0, False, "0") else 1, "fmt": fmt, "cc": cc}


def yt_key(vid, p, t=None):
    t = p["t"] if t is None else t
    return "%s_%dx%d_%d%s%s%s%s" % (vid, p["w"], p["h"], p["fps"], "_g" if p["grey"] else "",
                                    "_ns" if not p["sound"] else "", "_kbw" if p["fmt"] == "ktvr-bw" else "",
                                    "_t%d" % int(t * 10) if t > 0 else "")


def yt_ffmpeg_input(url, hdr, p):
    """ffmpeg's options for one input. Small probe: YouTube's DASH files say what they hold in their header."""
    cmd = []
    if url.startswith("http"):
        cmd += ["-reconnect", "1", "-reconnect_on_network_error", "1", "-reconnect_delay_max", "5"]
        ua = hdr.get("User-Agent")
        other = "".join("%s: %s\r\n" % (k, v) for k, v in hdr.items() if k.lower() != "user-agent")
        if ua:
            cmd += ["-user_agent", ua]
        if other:
            cmd += ["-headers", other]
    cmd += ["-probesize", "65536", "-analyzeduration", "0"]
    if p["t"] > 0:
        cmd += ["-ss", "%.1f" % p["t"]]
    return cmd + ["-i", url]


def yt_ffmpeg_video(ff, inp, p, vout, progress=True):
    """ffmpeg command for the picture alone (the sound has its own ffmpeg, so the first picture does not wait
    for the sound's stream to open: ffmpeg opens its inputs one after the other).
    p["fmt"] "ktvr-bw": raw RGB frames to vout (a pipe for ktv-prerender.py)."""
    cmd = [ff, "-nostdin", "-hide_banner", "-loglevel", "error"]
    if progress:
        cmd += ["-progress", "pipe:1", "-nostats"]
    cmd += yt_ffmpeg_input(inp[0], inp[1], p)
    # exactly the player's size (black bars in the picture): then the Kobo copies it instead of scaling it
    vf = ("fps=%d,scale=w=%d:h=%d:force_original_aspect_ratio=decrease:force_divisible_by=2:flags=bicubic,"
          "pad=%d:%d:(ow-iw)/2:(oh-ih)/2") % (p["fps"], p["w"], p["h"], p["w"], p["h"])
    if p["fmt"] == "ktvr-bw":
        return cmd + ["-map", "0:v:0", "-vf", vf + ",format=rgb24", "-an", "-sn", "-f", "rawvideo", vout]
    if p["grey"]:
        vf += ",format=gray,format=yuv420p"
    off = ["-output_ts_offset", "%.1f" % p["t"]] if p["t"] > 0 else []
    # fragmented: playable while written; delay_moov keeps the real start time of a transcode from the middle.
    # Fragments of 0.2 s (frag_duration) and a 5-frame look-ahead: the first picture leaves after a few frames,
    # not a whole GOP (same size and picture: PSNR 45.45 vs 45.51 dB with the default 10-frame look-ahead).
    # -flush_packets 1: each fragment reaches the file (and so the Kobo) at once; by default ffmpeg holds a
    # file's output in a 32 KB buffer, which kept the first picture back ~0.13 s
    frag = ["-movflags", "+frag_keyframe+delay_moov+default_base_moof", "-frag_duration", "200000",
            "-flush_packets", "1"]
    return cmd + ["-map", "0:v:0", "-vf", vf, "-c:v", "libx264", "-preset", "veryfast", "-tune", "fastdecode",
                  "-x264-params", "rc-lookahead=5", "-profile:v", "baseline", "-pix_fmt", "yuv420p", "-crf", "23",
                  "-g", str(p["fps"] * 2), "-bf", "0", "-an", "-sn"] + off + frag + ["-f", "mp4", vout]


def yt_ffmpeg_audio(ff, inp, p, aout):
    off = ["-output_ts_offset", "%.1f" % p["t"]] if p["t"] > 0 else []
    frag = ["-movflags", "+frag_keyframe+delay_moov+default_base_moof", "-frag_duration", "500000",
            "-flush_packets", "1"]
    return ([ff, "-nostdin", "-hide_banner", "-loglevel", "error"] + yt_ffmpeg_input(inp[0], inp[1], p) +
            ["-map", "0:a:0", "-vn", "-sn", "-c:a", "aac", "-b:a", "128k", "-ac", "2", "-ar", "48000"] + off + frag +
            ["-f", "mp4", aout])


def yt_ffmpeg_args(ff, inputs, p, vout, aout, progress=True):
    """one ffmpeg command for picture and sound (tools/speedtest-report.py makes its clips with it; the bridge
    itself runs yt_ffmpeg_video and yt_ffmpeg_audio as two processes)"""
    cmd = yt_ffmpeg_video(ff, inputs[0], p, vout, progress)
    if not aout:
        return cmd
    k = cmd.index("-map")
    extra_in = yt_ffmpeg_input(inputs[-1][0], inputs[-1][1], p) if len(inputs) > 1 else []
    a = yt_ffmpeg_audio(ff, inputs[-1], p, aout)
    aout_opts = a[a.index("-map"):]
    aout_opts[1] = "%d:a:0" % (len(inputs) - 1)
    return cmd[:k] + extra_in + cmd[k:] + aout_opts


def yt_format(p):
    """yt-dlp -f: the smallest standard height that still covers the player (less for the PC to fetch and
    decode), H.264 first (cheapest for the PC to decode), at most 30 fps (the Kobo gets 10)."""
    step = next((s for s in (144, 240, 360, 480, 720, 1080) if s >= p["h"]), 1080)
    v = "bv*[height<=?%d]" % step
    alts = [v + "[vcodec^=avc1][fps<=?30]", v + "[fps<=?30]", v]
    if p["sound"]:
        return "/".join(["%s+ba[ext=m4a]" % alts[0]] + ["%s+ba" % a for a in alts] + ["b[height<=?%d]" % step, "b"])
    return "/".join(alts + ["b[height<=?%d]" % step, "b"])


def yt_spawn(job, cmd, **kw):
    """a helper process of this job (its own process group, so a stop kills all of it)"""
    proc = subprocess.Popen(cmd, start_new_session=True, **kw)
    if job is not None:
        job["procs"].append(proc)
        if job.get("stopped"):
            yt_kill(job)
    return proc


def yt_kill(job):
    for proc in list(job.get("procs") or []):
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, 9)
            except OSError:
                try:
                    proc.kill()
                except OSError:
                    pass


def yt_info_get(ytdlp, vid, fmt, job=None):
    """yt-dlp -J for this video and format, or the answer kept from a moment ago: (info, cached)"""
    k = (vid, fmt)
    now = time.time()
    with _yt_lock:
        hit = _yt_info.get(k)
        if hit and hit[0] > now:
            return hit[1], True
    proc = yt_spawn(job, [ytdlp, "-J", "--no-playlist", "--no-warnings", "-f", fmt, "--",
                          "https://www.youtube.com/watch?v=" + vid], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        out, err = proc.communicate(timeout=90)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.communicate()
        raise RuntimeError("yt-dlp took more than 90 s")
    if job is not None and job.get("stopped"):
        raise YtStopped()
    if proc.returncode != 0:
        raise RuntimeError("yt-dlp: " + (err or b"").decode("utf-8", "replace").strip()[-200:])
    full = json.loads(out.decode("utf-8", "replace"))
    info = {k2: full.get(k2) for k2 in ("duration", "requested_formats", "url", "acodec", "vcodec", "http_headers",
                                         "subtitles", "automatic_captions")}
    urls = [f.get("url") or "" for f in (info.get("requested_formats") or [info])]
    exp = [int(m.group(1)) for m in (re.search(r"[?&/]expire[=/](\d{9,11})", u) for u in urls) if m]
    until = min(now + YT_INFO_TTL, (min(exp) - 600) if exp else now + 3600)
    if until > now:
        with _yt_lock:
            _yt_info[k] = (until, info)
            for old in sorted(_yt_info, key=lambda x: _yt_info[x][0])[:max(0, len(_yt_info) - 64)]:
                del _yt_info[old]
    return info, False


def yt_resolve(ytdlp, vid, p, job=None):
    """the stream addresses (+ the headers they need) for this video: (inputs, has_audio, duration, info)"""
    info, cached = yt_info_get(ytdlp, vid, yt_format(p), job)
    if job is not None:
        job["resolved_from"] = "memory" if cached else "yt-dlp"
    fmts = info.get("requested_formats") or [info]
    out = []
    for f in fmts:
        if f.get("url"):
            out.append((f["url"], dict(f.get("http_headers") or info.get("http_headers") or {})))
    if not out:
        raise RuntimeError("yt-dlp gave no stream address")
    has_audio = len(out) > 1 or (fmts[0].get("acodec") not in (None, "none"))
    return out, has_audio, info.get("duration"), info


# --- captions
def yt_cc_track(lst):
    """the WebVTT entry of one language's track list (YouTube's timedtext can give any of its formats as vtt)"""
    lst = [x for x in (lst or []) if isinstance(x, dict) and str(x.get("url") or "").startswith(("http://", "https://"))]
    for x in lst:
        if x.get("ext") == "vtt":
            return x
    for x in lst:
        if "/api/timedtext" in x["url"]:
            u = re.sub(r"([?&])fmt=[^&]*", r"\1fmt=vtt", x["url"])
            return dict(x, url=u if "fmt=vtt" in u else u + "&fmt=vtt", ext="vtt")
    return None


def yt_cc_pick(info, lang):
    """the caption track for `lang`: {"lang", "auto", "url", "headers"} or None"""
    subs = {k: v for k, v in (info.get("subtitles") or {}).items() if k != "live_chat"}
    auto = info.get("automatic_captions") or {}
    lang_l = lang.lower()
    base = lang_l.split("-")[0]
    order = [(subs, False, lambda k: k.lower() == lang_l),
             (subs, False, lambda k: k.lower().split("-")[0] == base),
             (auto, True, lambda k: k.lower() == base + "-orig"),
             (auto, True, lambda k: k.lower() == lang_l),
             (auto, True, lambda k: k.lower().split("-")[0] == base),
             (subs, False, lambda k: True)]  # nothing in that language: the first track it has (like the page)
    for d, is_auto, ok in order:
        for k in sorted(d):
            tr = ok(k) and yt_cc_track(d[k])
            if tr:
                return {"lang": k, "auto": is_auto, "url": tr["url"],
                        "headers": dict(tr.get("http_headers") or info.get("http_headers") or {})}
    return None


def _vtt_ts(s):
    t = 0.0
    for part in s.split(":"):
        t = t * 60 + float(part)
    return t


def _vtt_fmt(t):
    ms = int(round(t * 1000))
    return "%02d:%02d:%02d.%03d" % (ms // 3600000, ms // 60000 % 60, ms // 1000 % 60, ms % 1000)


def yt_vtt_cues(text):
    """WebVTT -> [[start, end, text]]: tags and settings removed, entities decoded, cues of 50 ms or less dropped
    (YouTube's automatic captions repeat each line in a 10 ms cue), the same text twice in a row merged.
    The same rules as the YouTube page's kt.parseVTT (ktyt_player.lua) and ktyt_cache.parseVtt."""
    cues = []
    for block in re.split(r"\n\n+", text.replace("\r\n", "\n").replace("\r", "\n")):  # (a line of spaces is text)
        lines = block.split("\n")
        i = next((k for k, ln in enumerate(lines) if "-->" in ln), None)
        if i is None:
            continue
        m = re.match(r"\s*([\d:.]+)\s*-->\s*([\d:.]+)", lines[i])
        if not m:
            continue
        try:
            a, e = _vtt_ts(m.group(1)), _vtt_ts(m.group(2))
        except ValueError:
            continue
        body = re.sub(r"<[^>]*>", "", "\n".join(lines[i + 1:]))
        for ent, ch in (("&lt;", "<"), ("&gt;", ">"), ("&#39;", "'"), ("&quot;", '"'), ("&nbsp;", " "), ("&amp;", "&")):
            body = body.replace(ent, ch)
        txt = "\n".join(ln.strip() for ln in body.split("\n") if ln.strip())
        if not txt or e - a <= 0.05:
            continue
        if cues and cues[-1][2] == txt and a - cues[-1][1] < 0.5:
            cues[-1][1] = max(cues[-1][1], e)
            continue
        cues.append([a, e, txt])
    return cues


def yt_vtt_clean(text):
    out = ["WEBVTT", ""]
    for a, e, txt in yt_vtt_cues(text):
        txt = txt.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("-->", "->")
        out += ["%s --> %s" % (_vtt_fmt(a), _vtt_fmt(e)), txt, ""]
    return "\n".join(out)


def yt_cc_path(vid, lang):
    return os.path.join(YT_DIR, "%s.cc-%s.vtt" % (vid, re.sub(r"[^A-Za-z0-9-]", "", lang)))


def yt_cc_get(job, lang, wait=20.0):
    """the cleaned track for `lang` (fetched once per video and language, kept on disk): (path, meta) or (None, why)"""
    path = yt_cc_path(job["vid"], lang)
    cc = job["cc"]
    with job["cv"]:
        ent = cc.get(lang)
        if ent and ent["state"] == "ready" and not os.path.exists(ent["path"]):  # (removed to keep the cache small)
            ent = cc[lang] = None
        if ent is None and os.path.exists(path):
            ent = cc[lang] = {"state": "ready", "path": path, "lang": lang, "auto": None}
            try:
                with open(path) as f:
                    m = re.search(r"NOTE kobotools lang=(\S+) auto=(\d)", f.read(200))
                if m:
                    ent["lang"], ent["auto"] = m.group(1), m.group(2) == "1"
            except OSError:
                pass
        if ent is None:
            ent = cc[lang] = {"state": "pending"}
            threading.Thread(target=yt_cc_fetch, args=(job, lang, path), daemon=True).start()
        if ent["state"] == "pending" and wait:
            job["cv"].wait_for(lambda: cc[lang]["state"] != "pending", timeout=wait)
        ent = cc[lang]
    if ent["state"] == "ready":
        return ent["path"], ent
    return None, ent.get("why") or "the PC is still fetching the captions"


def yt_cc_fetch(job, lang, path):
    ent = {"state": "none", "why": "no captions"}
    try:
        info = job.get("info")
        if info is None:  # a transcode kept from before: yt-dlp's answer (kept, or asked again)
            ytdlp = yt_tools()[0]
            if not ytdlp:
                raise RuntimeError("yt-dlp is not installed on this PC")
            info = yt_info_get(ytdlp, job["vid"], yt_format(job["p"]))[0]
        pick = yt_cc_pick(info, lang)
        if pick:
            import urllib.request
            req = urllib.request.Request(pick["url"], headers=pick["headers"])
            with urllib.request.urlopen(req, timeout=20) as r:
                data = r.read(4 * 1024 * 1024 + 1)
            if len(data) > 4 * 1024 * 1024:
                raise RuntimeError("caption track too large")
            text = yt_vtt_clean(data.decode("utf-8", "replace"))
            text = text.replace("WEBVTT\n", "WEBVTT\n\nNOTE kobotools lang=%s auto=%d\n" % (
                re.sub(r"\s", "", pick["lang"]), 1 if pick["auto"] else 0), 1)
            os.makedirs(YT_DIR, exist_ok=True)
            tmp = "%s.%s.part" % (path, secrets.token_hex(4))
            with open(tmp, "w") as f:
                f.write(text)
            os.replace(tmp, path)
            ent = {"state": "ready", "path": path, "lang": pick["lang"], "auto": pick["auto"]}
    except Exception as e:  # (a caption track never breaks the video)
        ent = {"state": "error", "why": "captions: %s" % e}
    with job["cv"]:
        job["cc"][lang] = ent
        job["cv"].notify_all()


# --- the transcode
def yt_job_run(job):
    ytdlp, ff = yt_tools()
    p = job["p"]
    vpart = job["vpart"]
    aout = None
    try:
        inputs, has_audio, dur, info = yt_resolve(ytdlp, job["vid"], p, job)
        job["dur"], job["info"] = dur, info
        if p["cc"]:
            yt_cc_get(job, p["cc"], wait=0)  # fetched next to the transcode
        aout = job["apart"] if has_audio and p["sound"] else None
        job["has_audio"] = bool(aout)
        with job["cv"]:
            if job.get("stopped"):
                raise YtStopped()
            job["state"] = "transcoding"
            job["cv"].notify_all()
        errf = open(job["vpath"] + ".log", "w")

        def sound():  # started just after the picture's ffmpeg (the picture is wanted first)
            return yt_spawn(job, yt_ffmpeg_audio(ff, inputs[-1], p, aout), stdout=subprocess.DEVNULL,
                            stderr=errf) if aout else None
        if p["fmt"] == "ktvr-bw":
            cmd = yt_ffmpeg_video(ff, inputs[0], p, "pipe:1", progress=False)
            ffp = yt_spawn(job, cmd, stdout=subprocess.PIPE, stderr=errf)
            enc = yt_spawn(job, [sys.executable, YT_PRERENDER, "encode", "-", vpart, "--stream", "--progress",
                                 "--profile", "bw", "--raw-size", "%dx%d" % (p["w"], p["h"]), "--fps", str(p["fps"])],
                           stdin=ffp.stdout, stdout=subprocess.PIPE, stderr=errf)
            ffp.stdout.close()
            aproc = sound()
            for line in enc.stdout:  # "t=<seconds>" per frame written
                s = line.decode("ascii", "replace").strip()
                if s.startswith("t="):
                    try:
                        job["done_s"] = p["t"] + float(s[2:])
                    except ValueError:
                        pass
            rc_e, rc_f = enc.wait(), ffp.wait()
            rc = rc_e or rc_f
        else:
            proc = yt_spawn(job, yt_ffmpeg_video(ff, inputs[0], p, vpart), stdout=subprocess.PIPE, stderr=errf)
            aproc = sound()
            for line in proc.stdout:  # -progress: key=value lines
                k, _, v = line.decode("ascii", "replace").strip().partition("=")
                if k == "out_time_us" and v.lstrip("-").isdigit():
                    job["done_s"] = p["t"] + max(0, int(v)) / 1e6
            rc = proc.wait()
        rc = rc or (aproc.wait() if aproc else 0)
        errf.close()
        if job.get("stopped"):
            raise YtStopped()
        if rc != 0 or not os.path.exists(vpart) or not os.path.getsize(vpart):
            try:
                err = open(job["vpath"] + ".log").read().strip()[-200:]
            except OSError:
                err = ""
            raise RuntimeError("ffmpeg failed: " + (err or "exit %d" % rc))
        os.replace(vpart, job["vpath"])
        if aout:
            os.replace(aout, job["apath"])
        job["state"] = "finishing"
        # a file with its index for later plays: a player that can seek reads every fragment's header of a
        # fragmented MP4 when it opens it (hundreds of requests for a long video); a KTVR stream has none
        for src in [job["vpath"]] + ([job["apath"]] if aout else []):
            dst = yt_fs(src)
            if src.endswith(".ktvr"):
                cmd = [sys.executable, YT_PRERENDER, "index", src, dst + ".part"]
            else:
                cmd = [ff, "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-copyts", "-i", src, "-c", "copy",
                       "-movflags", "+faststart", "-f", "mp4", dst + ".part"]
            r = subprocess.run(cmd, capture_output=True, timeout=600)
            if r.returncode != 0:
                raise RuntimeError("finishing failed: " + r.stderr.decode("utf-8", "replace")[-200:])
            os.replace(dst + ".part", dst)
        job["state"] = "done"
        yt_gc_files()
    except (OSError, ValueError, RuntimeError, YtStopped, subprocess.SubprocessError) as e:
        if job.get("stopped") or isinstance(e, YtStopped):
            job["state"] = "stopped"
            job["err"] = "stopped"
            yt_kill(job)
            for proc in job["procs"]:
                try:
                    proc.wait(timeout=5)
                except subprocess.SubprocessError:
                    pass
            for f in (vpart, aout, job["vpath"] + ".log"):
                try:
                    if f:
                        os.remove(f)
                except OSError:
                    pass
        else:
            job["state"] = "error"
            job["err"] = str(e)
    finally:
        with job["cv"]:
            job["cv"].notify_all()


def yt_fs(path):
    """the plain (faststart / indexed) copy of a finished fragmented transcode"""
    root, ext = os.path.splitext(path)
    return root + ".fs" + ext


def yt_gc_files(cap_mb=None):
    """Keep the cache folder under its size: oldest-used finished transcodes go first (none in use)."""
    if cap_mb is None:
        cap_mb = int((Handler.conf or {}).get("yt_cache_mb") or 4000)
    busy = set()
    with _yt_lock:
        for j in _yt_jobs.values():
            busy.update((j["vpath"], j["apath"], yt_fs(j["vpath"]), yt_fs(j["apath"]), j["vpart"], j["apart"]))
            busy.update(e.get("path") for e in j["cc"].values() if e.get("path"))
    files = []
    for f in glob.glob(os.path.join(YT_DIR, "*")):
        try:
            st = os.stat(f)
        except OSError:
            continue
        files.append((st.st_atime if f not in busy else float("inf"), st.st_size, f))
    total = sum(x[1] for x in files)
    for at, size, f in sorted(files):
        if total <= cap_mb * 1024 * 1024 or at == float("inf"):
            break
        try:
            os.remove(f)
            total -= size
        except OSError:
            pass


def yt_job_stop(job):
    """stop a job's ffmpeg / yt-dlp now (lock held by the caller); the job thread cleans up (its unfinished
    files have names of their own, so a new transcode of the same video can start at once)"""
    with job["cv"]:
        if job["state"] not in YT_RUNNING:
            return False
        job["stopped"] = True
        job["state"] = "stopped"
        job["err"] = "stopped"
        job["cv"].notify_all()
    yt_kill(job)
    return True


def yt_gc_sessions():
    now = time.time()
    for sid, s in list(_yt.items()):
        if now - s["t"] > 1800:
            del _yt[sid]
    live = {s["job"]["key"] for s in _yt.values()}
    for key, j in list(_yt_jobs.items()):
        if key not in live and j["state"] in ("done", "error", "stopped"):
            del _yt_jobs[key]
            if j["p"]["t"] > 0:  # a transcode from the middle is only for that session
                for f in (j["vpath"], j["apath"], yt_fs(j["vpath"]), yt_fs(j["apath"])):
                    try:
                        os.remove(f)
                    except OSError:
                        pass
        elif key not in live and j["state"] in YT_RUNNING and now - j["t0"] > 1800:
            yt_job_stop(j)


def yt_drop_session(sid, keep_key=None):
    """end session `sid` (lock held); its transcode stops when no other session uses it: True if stopped"""
    s = _yt.pop(sid or "", None)
    if not s:
        return False
    j = s["job"]
    if j["key"] == keep_key or any(o["job"] is j for o in _yt.values()):
        return False
    return yt_job_stop(j)


def yt_stop(b):
    with _yt_lock:
        if (b.get("sid") or "") not in _yt:
            raise ValueError("no such video session")
        return {"ok": True, "stopped": yt_drop_session(b.get("sid"))}


def yt_start(b):
    vid = yt_id(b.get("id") or b.get("url"))
    p = yt_profile(b)
    ytdlp, ff = yt_tools()
    if not ytdlp:
        raise ValueError("yt-dlp is not installed on this PC (pipx install yt-dlp, or pip install -U yt-dlp)")
    if not ff:
        raise ValueError("ffmpeg is not installed on this PC")
    os.makedirs(YT_DIR, exist_ok=True)
    whole = yt_key(vid, p, 0)
    ext = ".ktvr" if p["fmt"] == "ktvr-bw" else ".mp4"
    if p["t"] > 0 and os.path.exists(os.path.join(YT_DIR, whole + ".fs" + ext)):
        p["t"] = 0.0  # the whole video is here already: seek in it instead
    key = yt_key(vid, p)
    replaced = False
    with _yt_lock:
        yt_gc_sessions()
        if b.get("replaces"):
            replaced = yt_drop_session(str(b.get("replaces")), keep_key=key)
        job = _yt_jobs.get(key)
        if not job or job["state"] in ("error", "stopped"):
            vpath, apath = os.path.join(YT_DIR, key + ext), os.path.join(YT_DIR, key + ".m4a")
            tag = secrets.token_hex(4)
            job = {"key": key, "whole": whole, "vid": vid, "p": p, "vpath": vpath, "apath": apath, "t0": time.time(),
                   "vpart": "%s.%s.part" % (vpath, tag), "apart": "%s.%s.part" % (apath, tag),
                   "cv": threading.Condition(), "done_s": p["t"], "err": "", "dur": None, "procs": [], "cc": {},
                   "info": None}
            if os.path.exists(yt_fs(vpath)):  # transcoded before
                job["state"], job["has_audio"] = "done", os.path.exists(yt_fs(apath))
                for f in (vpath, apath, yt_fs(vpath), yt_fs(apath)):
                    if os.path.exists(f):
                        os.utime(f)
            else:
                if p["t"] > 0:  # a new seek of this video at this size: the older seeks are not watched any more
                    for o in list(_yt_jobs.values()):
                        if o["whole"] == whole and o["p"]["t"] > 0 and o["state"] in YT_RUNNING:
                            replaced = yt_job_stop(o) or replaced
                # (restarts of the same video don't count: the Kobo only plays one at a time)
                if len([j for j in _yt_jobs.values() if j["state"] in YT_RUNNING and j["vid"] != vid]) >= 2:
                    raise ValueError("two videos are already being prepared; wait a moment")
                job["state"], job["has_audio"] = "resolving", bool(p["sound"])
                threading.Thread(target=yt_job_run, args=(job,), daemon=True).start()
            _yt_jobs[key] = job
        sid = secrets.token_urlsafe(18)
        # finished already: the plain copy; else the fragmented file that grows (for the whole session)
        _yt[sid] = {"job": job, "t": time.time(), "fs": job["state"] == "done"}
    if p["cc"] and job["state"] == "done":
        yt_cc_get(job, p["cc"], wait=0)
    return dict(yt_status(sid, wait=b.get("wait", 1) not in (0, False, "0")), sid=sid, replaced=replaced)


def yt_status(sid, wait=True):
    s = _yt.get(sid or "")
    if not s:
        raise ValueError("no such video session")
    s["t"] = time.time()
    j = s["job"]
    if wait and j["state"] == "resolving":  # yt-dlp is still looking: wait for the answer a little
        with j["cv"]:
            j["cv"].wait_for(lambda: j["state"] != "resolving", timeout=12)

    def size(*fs):
        for g in fs:
            if os.path.exists(g):
                return os.path.getsize(g)
        return 0
    p = j["p"]
    cc = (j["cc"].get(p["cc"]) or {}) if p["cc"] else {}
    vname = "v.ktvr" if p["fmt"] == "ktvr-bw" else "v.mp4"
    return {"state": j["state"], "error": j["err"], "done_s": round(j["done_s"], 1), "duration": j["dur"],
            "start": p["t"], "video": "/api/yt/s/%s/%s" % (sid, vname), "format": p["fmt"],
            "audio": "/api/yt/s/%s/a.m4a" % sid if j.get("has_audio") else None,
            "cc": "/api/yt/s/%s/cc.vtt" % sid if cc.get("state") in ("pending", "ready") else None,
            "cc_state": cc.get("state"), "cc_lang": cc.get("lang"), "cc_auto": cc.get("auto"),
            "bytes": size(j["vpath"], j["vpart"]) + (size(j["apath"], j["apart"]) if j.get("has_audio") else 0)}


def yt_serve_cc(h, s, lang):
    j = s["job"]
    lang = lang or j["p"]["cc"] or "en"
    if not YT_LANG.match(lang):
        return h._reply(400, {"error": "lang: a language code like en or pt-BR"})
    end = time.time() + 60
    while j["state"] == "resolving" and time.time() < end:
        with j["cv"]:
            j["cv"].wait_for(lambda: j["state"] != "resolving", timeout=1)
    if j["state"] in ("error", "stopped") and j.get("info") is None:
        return h._reply(502, {"error": j["err"]})
    path, why = yt_cc_get(j, lang)
    try:
        with open(path or "", "rb") as f:
            data = f.read()
    except OSError:
        return h._reply(404, {"error": why if isinstance(why, str) else "no captions"})
    h.send_response(200)
    h.send_header("Content-Type", "text/vtt; charset=utf-8")
    h.send_header("Content-Length", str(len(data)))
    h.end_headers()
    if h.command != "HEAD":
        h.wfile.write(data)


def yt_serve(h, sid, which, query=None):
    """Send a transcoded file to the Kobo: growing (as written) or finished (with Range)."""
    s = _yt.get(sid)
    if not s:
        return h._reply(404, {"error": "no such video session"})
    s["t"] = time.time()
    j = s["job"]
    if which == "cc.vtt":
        return yt_serve_cc(h, s, ((query or {}).get("lang") or [""])[0])
    if which.startswith("v.") and which != ("v.ktvr" if j["p"]["fmt"] == "ktvr-bw" else "v.mp4"):
        return h._reply(404, {"error": "this session's video is " + j["p"]["fmt"]})
    path, part = (j["vpath"], j["vpart"]) if which.startswith("v.") else (j["apath"], j["apart"])
    if s.get("fs"):
        path = yt_fs(path)
    ctype = {"v.mp4": "video/mp4", "v.ktvr": "application/octet-stream"}.get(which, "audio/mp4")
    end = time.time() + 60
    while j["state"] == "resolving" or (j["state"] == "transcoding" and not os.path.exists(part)
                                        and not os.path.exists(path)):
        if time.time() > end:
            return h._reply(504, {"error": "the PC is still preparing the video"})
        if j["state"] == "resolving":
            with j["cv"]:  # woken at once when yt-dlp has answered
                j["cv"].wait_for(lambda: j["state"] != "resolving", timeout=0.5)
        else:
            time.sleep(0.01)
    if j["state"] == "error":
        return h._reply(502, {"error": j["err"]})
    if j["state"] == "stopped":
        return h._reply(410, {"error": "stopped"})
    if j["state"] in ("done", "finishing") or os.path.exists(path):
        if not os.path.exists(path):
            return h._reply(404, {"error": "no sound in this video" if which == "a.m4a" else "gone"})
        size = os.path.getsize(path)
        m = re.match(r"^bytes=(\d+)-(\d*)$", h.headers.get("Range", "").strip())
        start, last = 0, size - 1
        if m:
            start = int(m.group(1))
            last = min(int(m.group(2)), size - 1) if m.group(2) else size - 1
            if start >= size or last < start:
                h.send_response(416)
                h.send_header("Content-Range", "bytes */%d" % size)
                h.send_header("Content-Length", "0")
                h.end_headers()
                return
        h.send_response(206 if m else 200)
        h.send_header("Content-Type", ctype)
        h.send_header("Accept-Ranges", "bytes")
        h.send_header("Content-Length", str(last - start + 1))
        if m:
            h.send_header("Content-Range", "bytes %d-%d/%d" % (start, last, size))
        h.end_headers()
        if h.command == "HEAD":
            return
        with open(path, "rb") as f:
            f.seek(start)
            left = last - start + 1
            try:
                while left > 0:
                    data = f.read(min(left, 256 * 1024))
                    if not data:
                        break
                    h.wfile.write(data)
                    left -= len(data)
            except OSError:
                pass  # the Kobo seeked or stopped
        return
    # still being written: from the start, as it grows (no length, so the player knows it can't seek yet)
    m = re.match(r"^bytes=(\d+)-", h.headers.get("Range", "").strip())
    if m and int(m.group(1)) > 0:
        h.send_response(416)
        h.send_header("Content-Length", "0")
        h.end_headers()
        return
    h.send_response(200)
    h.send_header("Content-Type", ctype)
    h.send_header("Connection", "close")
    h.end_headers()
    h.close_connection = True
    try:
        f = open(part, "rb")
    except OSError:
        try:
            f = open(path, "rb")  # finished in the meantime
        except OSError:
            return  # stopped in the meantime
    with f:
        try:
            while True:
                data = f.read(256 * 1024)
                if data:
                    h.wfile.write(data)
                    s["t"] = time.time()
                    continue
                if j["state"] != "transcoding":  # finished (the open file is the same one, renamed) or stopped
                    rest = f.read() if j["state"] != "stopped" else b""
                    if rest:
                        h.wfile.write(rest)
                    break
                time.sleep(0.02)
        except OSError:
            pass


# ------------------------------------------------------------------ HTTP
class Handler(BaseHTTPRequestHandler):
    server_version = "cc-bridge/1"
    conf = None

    def log_message(self, fmt, *args):
        if self.server.verbose:
            sys.stderr.write("%s %s\n" % (self.address_string(), fmt % args))

    def _reply(self, code, obj):
        body = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _reply_raw(self, data, sha):
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-SHA1", sha)
        self.end_headers()
        self.wfile.write(data)

    def _authed(self, q):
        tok = self.headers.get("Authorization", "")
        tok = tok[7:] if tok.startswith("Bearer ") else (q.get("t", [""])[0])
        return hmac.compare_digest(tok.encode(), self.conf["token"].encode())

    def _body(self, limit=100000):
        n = int(self.headers.get("Content-Length") or 0)
        if n > limit:
            raise ValueError("too large")
        raw = self.rfile.read(n) if n else b"{}"
        return json.loads(raw.decode("utf-8") or "{}")

    def _route(self, method):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        if u.path == "/api/ping" and method == "GET":
            return self._reply(200, {"ok": True, "host": socket.gethostname(), "authed": self._authed(q)})
        m = YT_SID.match(u.path) if method == "GET" else None
        if m:  # YouTube for the Kobo: the session id is the key (see yt_serve)
            return yt_serve(self, m.group(1), m.group(2), q)
        if not self._authed(q):
            time.sleep(1)
            return self._reply(401, {"error": "bad token"})
        try:
            if method == "GET" and u.path == "/api/panes":
                return self._reply(200, {"panes": list_panes(q.get("all", ["0"])[0] == "1"), "loose": loose_sessions()})
            if method == "GET" and u.path == "/api/screen":
                return self._reply(200, capture(q.get("id", [""])[0], q.get("lines", ["300"])[0]))
            if method == "GET" and u.path == "/api/grid":
                return self._reply(200, grid(q.get("id", [""])[0], q.get("cols", ["80"])[0],
                                             q.get("back", ["0"])[0], q.get("since", [""])[0]))
            if method == "GET" and u.path == "/api/stream":
                a = [q.get("id", [""])[0], int(q.get("cols", ["80"])[0]), int(q.get("rows", ["40"])[0]),
                     int(q.get("back", ["0"])[0])]
                resolve(a[0])  # (a bad id is still answered as a normal error)
                self.connection.settimeout(15)
                self.send_response(200)
                self.send_header("Content-Type", "application/x-ndjson")
                self.end_headers()
                self.close_connection = True
                try:
                    stream(self.connection, self.wfile.write, *a)
                except OSError:
                    pass  # the Kobo went away
                except (RuntimeError, ValueError, subprocess.SubprocessError) as e:
                    try:
                        self.wfile.write(json.dumps({"error": str(e)}).encode("utf-8") + b"\n")
                    except OSError:
                        pass
                return
            if method == "POST" and u.path == "/api/input":
                b = self._body()
                send_input(b.get("id"), b.get("seq"))
                if b.get("quiet"):  # a live stream is open: it shows the result
                    return self._reply(200, {"ok": True})
                time.sleep(0.12)
                return self._reply(200, grid(b.get("id"), b.get("cols", 80), 0, ""))
            if method == "GET" and u.path == "/api/projects":
                return self._reply(200, {"projects": projects()})
            # --- link (Kobo side)
            if method == "POST" and u.path == "/api/link/poll":
                b = self._body()
                return self._reply(200, {"jobs": link_poll(b.get("info"), min(float(b.get("wait", 20)), 25))})
            if method == "POST" and u.path == "/api/link/result":
                link_result(self._body(limit=12 * 1024 * 1024))
                return self._reply(200, {"ok": True})
            # --- link (PC side, local only)
            if u.path.startswith("/api/link/") and self.client_address[0] not in ("127.0.0.1", "::1"):
                return self._reply(403, {"error": "local only"})
            if method == "GET" and u.path == "/api/link/status":
                return self._reply(200, {"seen_ago": round(time.time() - _link["seen"], 1) if _link["seen"] else None,
                                         "info": _link["info"]})
            if method == "POST" and u.path == "/api/link/ask":
                b = self._body()
                jid = link_enqueue(b.get("op"), b.get("args"))
                res = link_wait(jid, min(float(b.get("timeout", 40)), 120))
                return self._reply(200, res or {"id": jid, "ok": False, "error": "the Kobo didn't answer (is a Claude App open and Wi-Fi on?)"})
            if method == "POST" and u.path == "/api/video/start":
                b = self._body()
                return self._reply(200, video_start(b.get("url"), b.get("fps"), b.get("width")))
            if method == "GET" and u.path == "/api/video/frame":
                code, data, obj = video_frame(q.get("id", [""])[0], int(q.get("n", ["1"])[0] or 1))
                if data is not None:
                    return self._reply_raw(data, "")
                return self._reply(code, obj)
            if method == "POST" and u.path == "/api/yt/start":
                return self._reply(200, yt_start(self._body()))
            if method == "POST" and u.path == "/api/yt/stop":
                return self._reply(200, yt_stop(self._body()))
            if method == "GET" and u.path == "/api/yt/status":
                return self._reply(200, yt_status(q.get("sid", [""])[0]))
            if method == "GET" and u.path == "/api/claudepc/pipe":
                if not self.headers.get("Authorization", "").startswith("Bearer "):
                    return self._reply(403, {"ok": False, "error": "header token required"})
                pc = claudepc()
                self.wfile.write(b"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n\r\n")
                self.wfile.flush()
                self.close_connection = True
                self.connection.settimeout(None)
                try:
                    pc.attach(self.connection)
                except Exception as e:  # no browser / Xvfb: the Kobo sees the connection close
                    print("claudepc: %s" % e, flush=True)
                return
            if method == "GET" and u.path == "/api/claude/cookies":
                if not self.headers.get("Authorization", "").startswith("Bearer "):  # no ?t= (URLs end up in logs)
                    return self._reply(403, {"ok": False, "error": "header token required"})
                return self._reply(200, claude_cookies())
            if method == "GET" and u.path == "/api/ota/manifest":
                return self._reply(200, ota_manifest())
            if method == "GET" and u.path == "/api/ota/file":
                if OTA_REF:  # only paths the manifest publishes, from the commit it came from
                    oid = ref_files(fetch=False)[1].get(q.get("path", [""])[0])
                    if not oid:
                        return self._reply(404, {"error": "not published"})
                    data = ref_blob(oid)
                    return self._reply_raw(data, hashlib.sha1(data).hexdigest())
                full = ota_files().get(q.get("path", [""])[0])  # only paths the manifest publishes
                if not full:
                    return self._reply(404, {"error": "not published"})
                with open(full, "rb") as f:
                    data = f.read()
                return self._reply_raw(data, hashlib.sha1(data).hexdigest())
            if method == "POST":
                b = self._body()
                if u.path == "/api/send":
                    send_text(b.get("id"), b.get("text", ""), b.get("enter", True))
                elif u.path == "/api/keys":
                    send_keys(b.get("id"), b.get("keys"))
                elif u.path == "/api/new":
                    return self._reply(200, new_session(b.get("cwd"), b.get("prompt", ""), b.get("mode", "default"),
                                                        bool(b.get("continue"))))
                elif u.path == "/api/takeover":
                    return self._reply(200, takeover(b.get("pid")))
                elif u.path == "/api/kill":
                    kill_session(b.get("id"))
                    return self._reply(200, {"ok": True})
                else:
                    return self._reply(404, {"error": "not found"})
                time.sleep(0.4)  # let the TUI redraw, then return the new screen
                return self._reply(200, capture(b.get("id")) if b.get("id") else {"ok": True})
            return self._reply(404, {"error": "not found"})
        except (ValueError, RuntimeError, subprocess.SubprocessError) as e:
            return self._reply(400, {"error": str(e)})

    def do_GET(self):
        self._route("GET")

    def do_POST(self):
        self._route("POST")


def write_kobo(conf, kobo_root, host):
    d = os.path.join(kobo_root, ".kobotools", "ccremote")
    if not os.path.isdir(os.path.join(kobo_root, ".kobotools")):
        sys.exit("not a Kobo with kobotools: " + kobo_root)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "bridge.txt"), "w") as f:
        f.write("host=%s\nport=%d\ntoken=%s\n" % (host, conf["port"], conf["token"]))
    print("wrote", os.path.join(d, "bridge.txt"))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int)
    ap.add_argument("--show-config", action="store_true")
    ap.add_argument("--kobo", metavar="MOUNT", help="write host/port/token to the mounted Kobo and exit")
    ap.add_argument("--host", help="address the Kobo should use (default: this PC's LAN IP)")
    ap.add_argument("--new-token", action="store_true")
    ap.add_argument("--ota-ref", metavar="REF",
                    help="serve Kobo updates from this git ref (e.g. origin/my-branch, fetched at most once a minute) "
                         "instead of this checkout's files; saved, '-' goes back to the checkout")
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    conf = load_conf()
    if a.new_token:
        conf["token"] = ""
        os.remove(CONF_PATH)
        conf = load_conf()
    if a.port:
        conf["port"] = a.port
    if a.ota_ref is not None:
        conf["ota_ref"] = "" if a.ota_ref in ("-", "") else a.ota_ref
        fd = os.open(CONF_PATH, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump(conf, f, indent=1)
    global OTA_REF
    OTA_REF = conf.get("ota_ref") or None
    host = a.host or lan_ip()
    if a.show_config:
        print("host=%s\nport=%d\ntoken=%s" % (host, conf["port"], conf["token"]))
        return
    if a.kobo:
        write_kobo(conf, a.kobo, host)
        return
    if not shutil.which("tmux"):
        sys.exit("tmux is not installed")
    Handler.conf = conf
    srv = ThreadingHTTPServer((a.bind, conf["port"]), Handler)
    srv.verbose = a.verbose
    print("cc-bridge on http://%s:%d  (%d Claude Code panes visible)" % (host, conf["port"], len(list_panes())))
    if OTA_REF:
        try:
            ref_files(fetch=True)
        except (RuntimeError, subprocess.SubprocessError) as e:
            sys.exit("can't serve updates from %s: %s" % (OTA_REF, e))
        print("Kobo updates come from %s (checked on GitHub at most every %d s)" % (OTA_REF, OTA_FETCH_EVERY))
    else:
        print("Kobo updates come from this checkout: %s" % REPO)
    import signal
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))  # (so atexit runs: the hidden Brave closes too)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        views_restore_all()


if __name__ == "__main__":
    main()
