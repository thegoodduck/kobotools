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
        cmd += [prompt]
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

    def _authed(self, q):
        tok = self.headers.get("Authorization", "")
        tok = tok[7:] if tok.startswith("Bearer ") else (q.get("t", [""])[0])
        return hmac.compare_digest(tok.encode(), self.conf["token"].encode())

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > 100000:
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
