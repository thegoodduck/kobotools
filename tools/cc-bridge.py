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


if __name__ == "__main__":
    main()
