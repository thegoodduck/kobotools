#!/usr/bin/env python3
"""Offline test of cc-bridge's YouTube transcoding endpoints (/api/yt/*).

No network: a fake yt-dlp (written to a temp folder) answers with local files, ffmpeg transcodes them.
  python3 tools/cc-bridge-yt-test.py VIDEO [AUDIO]
VIDEO / AUDIO: local clips standing in for YouTube's video-only and audio-only streams (AUDIO optional).
Optional: KT_TEST_KTVDEC="qemu-arm-static /path/ktvdec" also plays the bridge's stream with ktvdec --bench.
Prints "<N> checks, <M> failed" and exits non-zero on failure.
"""
import importlib.util
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
checks = failed = 0


def check(ok, what):
    global checks, failed
    checks += 1
    if not ok:
        failed += 1
        print("FAIL:", what)
    return ok


def main():
    if len(sys.argv) < 2 or not os.path.exists(sys.argv[1]):
        sys.exit(__doc__)
    video = os.path.abspath(sys.argv[1])
    audio = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else None
    pr = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", video],
                        capture_output=True, timeout=30)
    dur = float(pr.stdout.decode().strip() or 0)
    mid = int(dur / 2)
    tmp = tempfile.mkdtemp(prefix="ccyt-")
    fake = os.path.join(tmp, "fake-yt-dlp")
    fmts = [{"url": video, "http_headers": {"User-Agent": "test"}, "vcodec": "avc1", "acodec": "none"}]
    if audio:
        fmts.append({"url": audio, "http_headers": {"User-Agent": "test"}, "vcodec": "none", "acodec": "mp4a"})
    info = {"id": "x", "duration": 60, "requested_formats": fmts}
    with open(fake, "w") as f:
        f.write("#!/bin/sh\n# fake yt-dlp: logs its arguments, prints a fixed answer\n"
                "echo \"$@\" >> %s\n"
                "for a in \"$@\"; do case \"$a\" in *v=FAILFAILFAI) echo 'ERROR: Video unavailable' >&2; exit 1;; esac; done\n"
                "sleep 0.3\ncat %s\n" % (shlex.quote(os.path.join(tmp, "args.log")),
                                       shlex.quote(os.path.join(tmp, "info.json"))))
    with open(os.path.join(tmp, "info.json"), "w") as f:
        json.dump(info, f)
    os.chmod(fake, 0o755)
    os.environ["KT_YTDLP"] = fake

    spec = importlib.util.spec_from_file_location("ccbridge", os.path.join(HERE, "cc-bridge.py"))
    B = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(B)
    B.YT_DIR = os.path.join(tmp, "cache")
    B.Handler.conf = {"token": "secret-token", "port": 0, "yt_cache_mb": 4000}
    srv = B.ThreadingHTTPServer(("127.0.0.1", 0), B.Handler)
    srv.verbose = False
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = "http://127.0.0.1:%d" % srv.server_address[1]

    def call(method, path, body=None, token="secret-token", hdr=None):
        h = dict(hdr or {})
        if token:
            h["Authorization"] = "Bearer " + token
        data = json.dumps(body).encode() if body is not None else None
        if data:
            h["Content-Type"] = "application/json"
        req = urllib.request.Request(base + path, data=data, headers=h, method=method)
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.status, r.read(), r.headers
        except urllib.error.HTTPError as e:
            return e.code, e.read(), e.headers

    def js(r):
        try:
            return json.loads(r[1].decode())
        except ValueError:
            return {}

    # id parsing
    for s, want in [("dQw4w9WgXcQ", "dQw4w9WgXcQ"), ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3", "dQw4w9WgXcQ"),
                    ("https://youtu.be/dQw4w9WgXcQ?si=x", "dQw4w9WgXcQ"), ("https://m.youtube.com/shorts/dQw4w9WgXcQ", "dQw4w9WgXcQ"),
                    ("https://www.youtube.com/watch?feature=a&v=dQw4w9WgXcQ", "dQw4w9WgXcQ")]:
        check(B.yt_id(s) == want, "yt_id(%s)" % s)
    for s in ["", "dQw4w9WgXc", "https://evil.example/watch?v=dQw4w9WgXcQ", "https://www.youtube.com.evil/watch?v=dQw4w9WgXcQ",
              "dQw4w9WgXcQ; rm -rf /", "-dQw4w9WgXc --exec"]:
        try:
            B.yt_id(s)
            check(False, "yt_id rejects %r" % s)
        except ValueError:
            check(True, "")

    # auth: start needs the token, the stream does not (but needs a real session id)
    r = call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ"}, token=None)
    check(r[0] == 401, "start without token -> 401 (got %d)" % r[0])
    r = call("POST", "/api/yt/start", {"id": "https://evil.example/x"})
    check(r[0] == 400, "bad id -> 400")
    r = call("GET", "/api/yt/s/" + "A" * 24 + "/v.mp4", token=None)
    check(r[0] == 404, "unknown session -> 404")
    r = call("GET", "/api/yt/status?sid=nope")
    check(r[0] == 400, "status of unknown session -> 400")
    check(call("GET", "/api/panes", token=None)[0] == 401, "other endpoints still need the token")

    # a video: start, then read the stream while it is being written
    t0 = time.time()
    r = call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "w": 1072, "h": 604, "fps": 10})
    st = js(r)
    t_start = time.time() - t0
    check(r[0] == 200 and st.get("sid"), "start -> sid (%s)" % r[1][:200])
    sid = st.get("sid", "")
    check(st.get("state") in ("transcoding", "done"), "state after start: %s" % st.get("state"))
    check(bool(st.get("audio")) == bool(audio), "audio stream listed when there is sound")
    args = open(os.path.join(tmp, "args.log")).read()
    check("-J" in args and "-- https://www.youtube.com/watch?v=dQw4w9WgXcQ" in args, "yt-dlp called with -J and the watch URL")
    check("avc1" in args and "height<=?720" in args, "format asks for H.264 up to 720p for a 604-high player")
    t1 = time.time()
    r = call("GET", st.get("video", "/x"), token=None)
    t_stream = time.time() - t1
    check(r[0] == 200 and r[1][4:8] == b"ftyp", "growing stream starts with ftyp (%d, %r)" % (r[0], r[1][:8]))
    grow = r[1]
    print("start answered in %.2f s; whole growing stream read in %.2f s (%d bytes)" % (t_start, t_stream, len(grow)))
    end = time.time() + 120
    while time.time() < end and js(call("GET", "/api/yt/status?sid=" + sid)).get("state") in ("resolving", "transcoding", "finishing"):
        time.sleep(0.2)
    st2 = js(call("GET", "/api/yt/status?sid=" + sid))
    check(st2.get("state") == "done", "transcode finished: %s %s" % (st2.get("state"), st2.get("error")))
    check(st2.get("done_s", 0) > dur * 0.8, "progress reached the end (%s of %.1f s)" % (st2.get("done_s"), dur))
    vpath = os.path.join(B.YT_DIR, "dQw4w9WgXcQ_1072x604_10.mp4")
    check(os.path.exists(vpath) and not os.path.exists(vpath + ".part"), "finished file renamed into the cache")
    fsdata = open(vpath[:-4] + ".fs.mp4", "rb").read()
    check(fsdata[4:8] == b"ftyp" and fsdata.find(b"moov") < fsdata.find(b"mdat"), "plain copy with the index in front")
    check(open(vpath, "rb").read() == grow, "the growing stream was the whole file, byte for byte")
    # finished: Range
    r = call("GET", st["video"], token=None, hdr={"Range": "bytes=100-199"})
    check(r[0] == 206 and len(r[1]) == 100 and r[1] == grow[100:200], "Range on the finished file -> 206, right bytes")
    check(r[2].get("Content-Range") == "bytes 100-199/%d" % len(grow), "Content-Range header")
    r = call("GET", st["video"], token=None, hdr={"Range": "bytes=%d-" % (len(grow) + 5)})
    check(r[0] == 416, "Range past the end -> 416")
    r = call("GET", st["video"], token=None)
    check(r[0] == 200 and r[2].get("Accept-Ranges") == "bytes" and int(r[2].get("Content-Length")) == len(grow),
          "finished file: 200 with length and Accept-Ranges")
    # what ffprobe sees: the cheap-to-decode shape
    pr = subprocess.run(["ffprobe", "-v", "error", "-show_entries",
                         "stream=codec_name,profile,width,height,r_frame_rate,has_b_frames,sample_rate,channels",
                         "-of", "json", vpath], capture_output=True, timeout=30)
    s0 = (json.loads(pr.stdout or b"{}").get("streams") or [{}])[0]
    check(s0.get("codec_name") == "h264" and "Baseline" in (s0.get("profile") or ""), "H.264 baseline (%s)" % s0.get("profile"))
    check(s0.get("width") == 1072 and s0.get("height") == 604, "exact player size (%sx%s)" % (s0.get("width"), s0.get("height")))
    check(s0.get("r_frame_rate") == "10/1" and s0.get("has_b_frames") == 0, "10 fps, no B-frames")
    if audio:
        apath = os.path.join(B.YT_DIR, "dQw4w9WgXcQ_1072x604_10.m4a")
        pr = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=codec_name,sample_rate,channels",
                             "-of", "json", apath], capture_output=True, timeout=30)
        a0 = (json.loads(pr.stdout or b"{}").get("streams") or [{}])[0]
        check(a0.get("codec_name") == "aac" and a0.get("sample_rate") == "48000" and a0.get("channels") == 2,
              "sound: AAC 48 kHz stereo (%s)" % a0)
        r = call("GET", st["audio"], token=None, hdr={"Range": "bytes=0-7"})
        check(r[0] == 206 and r[1][4:8] == b"ftyp", "audio stream served")

    # same video again: served from the cache at once, yt-dlp not asked again
    n_args = open(os.path.join(tmp, "args.log")).read().count("\n")
    t0 = time.time()
    st3 = js(call("POST", "/api/yt/start", {"id": "https://youtu.be/dQw4w9WgXcQ", "w": 1072, "h": 604, "fps": 10}))
    check(st3.get("state") == "done" and time.time() - t0 < 1.0, "cached: done at once (%s)" % st3.get("state"))
    check(open(os.path.join(tmp, "args.log")).read().count("\n") == n_args, "cached: yt-dlp not run again")
    check(st3.get("sid") != sid, "a new session id each start")
    r = call("GET", st3["video"], token=None)
    check(r[0] == 200 and r[1] == fsdata, "a later session gets the plain copy")
    # from the middle, whole file cached: same file (seek in it)
    st4 = js(call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "w": 1072, "h": 604, "fps": 10, "t": mid}))
    check(st4.get("state") == "done" and st4.get("start") == 0, "from 30 s with the whole video cached: whole file")
    # from the middle, not cached: a transcode that starts there, with real timestamps
    st5 = js(call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "w": 536, "h": 302, "fps": 10, "t": mid}))
    check(st5.get("start") == mid, "from the middle: transcode starts there")
    end = time.time() + 120
    while time.time() < end and js(call("GET", "/api/yt/status?sid=" + st5.get("sid", ""))).get("state") in ("resolving", "transcoding", "finishing"):
        time.sleep(0.2)
    p5 = os.path.join(B.YT_DIR, "dQw4w9WgXcQ_536x302_10_t%d.fs.mp4" % (mid * 10))
    pr = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "packet=pts_time", "-read_intervals", "%+#1",
                         "-select_streams", "v", "-of", "csv=p=0", p5], capture_output=True, timeout=30)
    first = float((pr.stdout.decode().split() or ["-1"])[0])
    check(mid - 1 <= first <= mid + 1, "timestamps of the transcode from %d s start there (%.2f)" % (mid, first))
    # errors
    st6 = call("POST", "/api/yt/start", {"id": "FAILFAILFAI"})
    j6 = js(st6)
    check(st6[0] == 200 and j6.get("state") == "error" and "unavailable" in j6.get("error", ""),
          "yt-dlp error is reported: %s" % j6)
    r = call("GET", j6.get("video", "/x"), token=None)
    check(r[0] == 502, "stream of a failed video -> 502")
    os.environ["KT_YTDLP"] = os.path.join(tmp, "no-such-yt-dlp")
    r = call("POST", "/api/yt/start", {"id": "abcdefghijk"})
    check(r[0] == 400 and b"yt-dlp is not installed" in r[1], "missing yt-dlp -> clear message")
    os.environ["KT_YTDLP"] = fake
    # cache cap: a tiny cap removes finished transcodes not in use, oldest first
    with B._yt_lock:
        B._yt.clear()
        B._yt_jobs.clear()
    before = len(os.listdir(B.YT_DIR))
    B.yt_gc_files(cap_mb=0)
    check(before > 0 and not [f for f in os.listdir(B.YT_DIR) if f.endswith(".mp4")], "cap 0: cache emptied (%d files before)" % before)

    # optional: ktvdec (ARM, under qemu) plays the bridge's stream, growing and finished
    kt = os.environ.get("KT_TEST_KTVDEC")
    if kt:
        st7 = js(call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "w": 1072, "h": 604, "fps": 10}))
        for label in ("growing", "finished"):
            if label == "finished":
                end = time.time() + 120
                while time.time() < end and js(call("GET", "/api/yt/status?sid=" + st7["sid"])).get("state") != "done":
                    time.sleep(0.2)
            t0 = time.time()
            r = subprocess.run(shlex.split(kt) + ["--bench", "-t", "1", "-w", "1072", "-h", "604", "--fps", "15", "-f", "bgrx",
                                                  base + st7["video"]], capture_output=True, timeout=600)
            out = r.stdout.decode()
            print("ktvdec over the bridge (%s, %.1f s): %s" % (label, time.time() - t0, " | ".join(out.strip().splitlines())))
            check(r.returncode == 0 and "frames 6" in out, "ktvdec plays the %s stream: %s" % (label, out[:80]))
    srv.shutdown()
    with B._yt_lock:
        for j in B._yt_jobs.values():
            if j.get("proc") and j["proc"].poll() is None:
                j["proc"].kill()
    shutil.rmtree(tmp, ignore_errors=True)
    print("%d checks, %d failed" % (checks, failed))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
