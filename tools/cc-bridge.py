#!/usr/bin/env python3
"""cc-bridge: remote control of Claude Code sessions (in tmux) from the Kobo app "Claude Code".

Runs on the PC. Every Claude Code session that lives in a tmux pane (any tmux server of this
user: the default one, nodeterm's `-L node-terminal`, ...) can be watched and driven:
screen text, typed messages (bracketed paste), keys (Enter, Esc, arrows, 1/2/3 for permission
prompts, Shift+Tab for the mode, Ctrl-C), plus new sessions in a project folder.

  python3 tools/cc-bridge.py                 # serve on the LAN (port 8765 by default)
  python3 tools/cc-bridge.py --show-config   # print host/port/token for the Kobo
  python3 tools/cc-bridge.py --kobo /run/media/$USER/KOBOeReader   # write the Kobo's config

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
import shlex
import shutil
import socket
import subprocess
import sys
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
}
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
    subprocess.run(["tmux", "-L", OWN_SOCKET, "new-session", "-d", "-s", name, "-x", "80", "-y", "60",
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


# ------------------------------------------------------------------ link: PC -> Kobo requests
# The kt_link plugin on the Kobo polls for queued jobs and posts the answers. Jobs can only be queued
# from this PC (127.0.0.1); the Kobo side only performs read-only operations.
import threading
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
        if not self._authed(q):
            time.sleep(1)
            return self._reply(401, {"error": "bad token"})
        try:
            if method == "GET" and u.path == "/api/panes":
                return self._reply(200, {"panes": list_panes(q.get("all", ["0"])[0] == "1")})
            if method == "GET" and u.path == "/api/screen":
                return self._reply(200, capture(q.get("id", [""])[0], q.get("lines", ["300"])[0]))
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
            if method == "GET" and u.path == "/api/ota/manifest":
                return self._reply(200, ota_manifest())
            if method == "GET" and u.path == "/api/ota/file":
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
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    conf = load_conf()
    if a.new_token:
        conf["token"] = ""
        os.remove(CONF_PATH)
        conf = load_conf()
    if a.port:
        conf["port"] = a.port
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
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
