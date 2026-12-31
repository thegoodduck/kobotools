#!/usr/bin/env python3
"""The real PC bridge (tools/cc-bridge.py, /api/yt/*) on 127.0.0.1 with a fake yt-dlp, for faststart_bench.lua.

  python3 -I fake_bridge.py VIDEO [AUDIO]
The fake yt-dlp waits FAKE_YTDLP_S seconds (default 0.3; real yt-dlp takes a few seconds, not measured
here) and "finds" the local clips VIDEO / AUDIO; ffmpeg really transcodes them. Prints one line
"PORT <port> TOKEN <token>", then serves until stdin closes. No request leaves the machine.
"""
import importlib.util
import json
import os
import shlex
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))


def main():
    video = os.path.abspath(sys.argv[1])
    audio = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else None
    tmp = tempfile.mkdtemp(prefix="ktfast-bridge-")
    fmts = [{"url": video, "http_headers": {"User-Agent": "test"}, "vcodec": "avc1", "acodec": "none"}]
    if audio:
        fmts.append({"url": audio, "http_headers": {"User-Agent": "test"}, "vcodec": "none", "acodec": "mp4a"})
    with open(os.path.join(tmp, "info.json"), "w") as f:
        json.dump({"id": "x", "duration": 10, "requested_formats": fmts}, f)
    fake = os.path.join(tmp, "fake-yt-dlp")
    with open(fake, "w") as f:
        f.write("#!/bin/sh\nsleep %s\ncat %s\n" % (shlex.quote(os.environ.get("FAKE_YTDLP_S", "0.3")),
                                                   shlex.quote(os.path.join(tmp, "info.json"))))
    os.chmod(fake, 0o755)
    os.environ["KT_YTDLP"] = fake
    spec = importlib.util.spec_from_file_location("ccbridge", os.path.join(ROOT, "tools", "cc-bridge.py"))
    B = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(B)
    B.YT_DIR = os.path.join(tmp, "cache")
    B.Handler.conf = {"token": "bench-token", "port": 0, "yt_cache_mb": 4000}
    srv = B.ThreadingHTTPServer(("127.0.0.1", 0), B.Handler)
    srv.verbose = False
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    print("PORT %d TOKEN bench-token" % srv.server_address[1], flush=True)
    sys.stdin.read()
    srv.shutdown()


if __name__ == "__main__":
    main()
