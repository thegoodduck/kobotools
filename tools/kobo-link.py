#!/usr/bin/env python3
"""kobo-link: ask the Kobo things over Wi-Fi, through cc-bridge and the kt_link plugin (read-only).

  python3 tools/kobo-link.py status                 # is the Kobo connected? (last poll, device info)
  python3 tools/kobo-link.py info                   # battery, memory, current app, KOReader version
  python3 tools/kobo-link.py ls  /mnt/onboard/.adds/kobotools
  python3 tools/kobo-link.py cat PATH [--tail 200]  # read a text file (tail = last N lines)
  python3 tools/kobo-link.py log [--tail 200]       # KOReader's crash.log (its main log)
  python3 tools/kobo-link.py shot out.png           # screenshot of the Kobo

The Kobo answers only while a Claude App is open and Wi-Fi is on. Paths are limited (on the Kobo)
to the kobotools / KOReader folders and /tmp.
"""
import argparse
import base64
import json
import os
import sys
import urllib.request

CONF = os.path.expanduser("~/.config/kobotools/cc-bridge.json")
LOG = "/mnt/onboard/.adds/koreader-kobo-v2025.08/koreader/crash.log"


def call(method, path, body=None, timeout=130):
    conf = json.load(open(CONF))
    req = urllib.request.Request("http://127.0.0.1:%d%s" % (conf["port"], path), method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + conf["token"], "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def ask(op, args, timeout=40):
    res = call("POST", "/api/link/ask", {"op": op, "args": args, "timeout": timeout})
    if not res.get("ok"):
        sys.exit("kobo: " + str(res.get("error")))
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["status", "info", "ls", "cat", "log", "shot"])
    ap.add_argument("arg", nargs="?")
    ap.add_argument("--tail", type=int, default=0)
    ap.add_argument("--timeout", type=float, default=40)
    a = ap.parse_args()
    if a.cmd == "status":
        print(json.dumps(call("GET", "/api/link/status"), indent=2))
    elif a.cmd == "info":
        print(json.dumps(ask("info", {}, a.timeout).get("data"), indent=2))
    elif a.cmd == "ls":
        for e in ask("ls", {"path": a.arg or "/mnt/onboard/.adds/kobotools"}, a.timeout).get("data", []):
            print("%-5s %10s  %s" % (e.get("mode", "?")[:4], e.get("size", ""), e.get("name")))
    elif a.cmd in ("cat", "log"):
        path = LOG if a.cmd == "log" else a.arg
        if not path:
            sys.exit("cat needs a path")
        res = ask("read", {"path": path, "tail": a.tail or (200 if a.cmd == "log" else 0)}, a.timeout)
        sys.stdout.write(res.get("data", ""))
    elif a.cmd == "shot":
        out = a.arg or "kobo-shot.png"
        res = ask("shot", {}, max(a.timeout, 60))
        with open(out, "wb") as f:
            f.write(base64.b64decode(res.get("data", "")))
        print("saved", out)


if __name__ == "__main__":
    main()
