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


# a YouTube-style automatic caption track: each line typed in with <c> timing tags, then repeated in a 10 ms cue
AUTO_VTT = """WEBVTT
Kind: captions
Language: en

00:00:00.000 --> 00:00:02.330 align:start position:0%
 
hello<00:00:00.320><c> world</c>

00:00:02.330 --> 00:00:02.340 align:start position:0%
hello world
 

00:00:02.340 --> 00:00:05.000 align:start position:0%
hello world
this<00:00:02.500><c> is</c><00:00:02.900><c> &amp;</c><00:00:03.000><c> fine</c>

00:00:05.000 --> 00:00:05.010 align:start position:0%
this is &amp; fine

"""
MANUAL_VTT = "WEBVTT\n\n1\n00:00:01.000 --> 00:00:03.000\n<i>Bonjour</i> &lt;tout&gt; le monde\n\n00:01:02.5 --> 00:01:04.000\nSecond\nline\n"


def slow_server(files, rate):
    """Range-capable HTTP server for local files, `rate` bytes/s per request (a slow stream source); /cc/* text"""
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    import re as _re

    class S(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            p = files.get(self.path.split("?")[0])
            if p is None:
                self.send_response(404)
                self.end_headers()
                return
            data = p.encode() if isinstance(p, str) and not os.path.exists(p) else None
            size = len(data) if data is not None else os.path.getsize(p)
            m = _re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
            a, b = (int(m.group(1)), int(m.group(2)) if m.group(2) else size - 1) if m else (0, size - 1)
            self.send_response(206 if m else 200)
            self.send_header("Content-Length", str(b - a + 1))
            self.send_header("Accept-Ranges", "bytes")
            if m:
                self.send_header("Content-Range", "bytes %d-%d/%d" % (a, b, size))
            self.end_headers()
            if data is not None:
                self.wfile.write(data[a:b + 1])
                return
            with open(p, "rb") as f:
                f.seek(a)
                left, t0, sent = b - a + 1, time.time(), 0
                try:
                    while left > 0:
                        d = f.read(min(left, 16 * 1024))
                        if not d:
                            break
                        self.wfile.write(d)
                        sent += len(d)
                        left -= len(d)
                        lag = sent / rate - (time.time() - t0)
                        if lag > 0:
                            time.sleep(lag)
                except OSError:
                    pass
    srv = ThreadingHTTPServer(("127.0.0.1", 0), S)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv, "http://127.0.0.1:%d" % srv.server_address[1]


def alive(job):
    return [p for p in job.get("procs") or [] if p.poll() is None]


def wait_dead(job, t=3.0):
    end = time.time() + t
    while time.time() < end and alive(job):
        time.sleep(0.05)
    return not alive(job)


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
    with open(fake, "w") as f:  # info-<id>.json when there is one, else info.json; SLOW* ids think for 3 s
        f.write("#!/bin/sh\n# fake yt-dlp: logs its arguments, prints a fixed answer\n"
                "echo \"$@\" >> %s\nans=%s\n"
                "for a in \"$@\"; do case \"$a\" in *v=FAILFAILFAI) echo 'ERROR: Video unavailable' >&2; exit 1;;\n"
                "  *v=SLOW*) sleep 3;; esac\n"
                "  id=${a##*v=}; [ -f %s/info-$id.json ] && ans=%s/info-$id.json; done\n"
                "sleep 0.3\ncat $ans\n" % (shlex.quote(os.path.join(tmp, "args.log")),
                                          shlex.quote(os.path.join(tmp, "info.json")), shlex.quote(tmp), shlex.quote(tmp)))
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
    # ---- captions: the bridge picks the track from yt-dlp's answer, fetches it and serves it as WebVTT
    cues = B.yt_vtt_cues(AUTO_VTT)
    check(cues == [[0.0, 2.33, "hello world"], [2.34, 5.0, "hello world\nthis is & fine"]],
          "automatic captions cleaned: tags gone, 10 ms repeats dropped (%r)" % cues)
    cues = B.yt_vtt_cues(MANUAL_VTT)
    check(cues == [[1.0, 3.0, "Bonjour <tout> le monde"], [62.5, 64.0, "Second\nline"]], "manual track: %r" % cues)
    clean = B.yt_vtt_clean(AUTO_VTT)
    check(clean.startswith("WEBVTT\n") and "<c>" not in clean and "&amp;" in clean and B.yt_vtt_cues(clean) ==
          B.yt_vtt_cues(AUTO_VTT), "cleaned WebVTT reads back the same, & escaped")
    check(B.yt_vtt_cues("WEBVTT\n\n00:00:01.000 --> 00:00:01.040\nblink\n\ngarbage\n\nx --> y\nz\n") == [],
          "tiny cues and garbage blocks skipped")
    srv_cc, cc_base = slow_server({"/cc/en.vtt": AUTO_VTT, "/cc/fr.vtt": MANUAL_VTT, "/cc/de.vtt": AUTO_VTT,
                                   "/cc/tl.vtt": "WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nauto-translated\n"}, 1e9)

    def tracks(name):
        return [{"ext": "json3", "url": cc_base + "/cc/" + name + ".json3"}, {"ext": "vtt", "url": cc_base + "/cc/" + name + ".vtt"}]
    info_cc = {"subtitles": {"fr": tracks("fr"), "live_chat": [{"ext": "json", "url": cc_base + "/x"}]},
               "automatic_captions": {"en-orig": tracks("en"), "en": tracks("tl"), "de": tracks("tl"), "de-orig": tracks("de")}}
    pk = B.yt_cc_pick(info_cc, "fr")
    check(pk and pk["lang"] == "fr" and not pk["auto"] and pk["url"].endswith("/fr.vtt"), "pick: own subtitles first, vtt")
    pk = B.yt_cc_pick(info_cc, "en")
    check(pk and pk["lang"] == "en-orig" and pk["auto"], "pick: no English subtitles -> automatic captions of the speech")
    pk = B.yt_cc_pick(info_cc, "en-GB")
    check(pk and pk["lang"] == "en-orig", "pick: en-GB -> en")
    pk = B.yt_cc_pick(info_cc, "ja")
    check(pk and pk["lang"] == "fr" and not pk["auto"], "pick: nothing in Japanese -> the first subtitle track")
    check(B.yt_cc_pick({"automatic_captions": info_cc["automatic_captions"]}, "ja") is None, "pick: nothing at all -> None")
    tt = B.yt_cc_track([{"ext": "srv3", "url": "https://www.youtube.com/api/timedtext?v=x&lang=en&fmt=srv3"}])
    check(tt and tt["url"].endswith("fmt=vtt"), "a timedtext track without vtt is asked as vtt (%s)" % (tt or {}).get("url"))
    with open(os.path.join(tmp, "info-CAPCAPCAPCA.json"), "w") as f:
        json.dump(dict(info, **info_cc), f)
    st = js(call("POST", "/api/yt/start", {"id": "CAPCAPCAPCA", "w": 320, "h": 180, "fps": 10, "cc": "en"}))
    sid = st.get("sid", "")
    end = time.time() + 20
    while time.time() < end and st.get("cc_state") == "pending":
        time.sleep(0.1)
        st = dict(js(call("GET", "/api/yt/status?sid=" + sid)), sid=sid)
    check(st.get("cc") == "/api/yt/s/%s/cc.vtt" % st.get("sid") and st.get("cc_state") == "ready" and
          st.get("cc_lang") == "en-orig" and st.get("cc_auto") is True, "status: captions ready (%s)" % {
              k: st.get(k) for k in ("cc", "cc_state", "cc_lang", "cc_auto")})
    r = call("GET", st.get("cc") or "/x", token=None)
    check(r[0] == 200 and r[2].get("Content-Type", "").startswith("text/vtt") and
          B.yt_vtt_cues(r[1].decode()) == B.yt_vtt_cues(AUTO_VTT), "cc.vtt: the cleaned track, no token needed")
    r = call("GET", "/api/yt/s/%s/cc.vtt?lang=fr" % st["sid"], token=None)
    check(r[0] == 200 and "Bonjour" in r[1].decode(), "cc.vtt?lang=fr: another language on request")
    check(call("GET", "/api/yt/s/%s/cc.vtt?lang=x<y" % st["sid"], token=None)[0] == 400, "cc.vtt: bad lang -> 400")
    check(call("POST", "/api/yt/start", {"id": "CAPCAPCAPCA", "cc": "en;rm"})[0] == 400, "start: bad cc -> 400")
    check(os.path.exists(B.yt_cc_path("CAPCAPCAPCA", "en")), "captions kept next to the transcodes")
    with open(os.path.join(tmp, "info-NOCAPNOCAPX.json"), "w") as f:
        json.dump(info, f)
    st = js(call("POST", "/api/yt/start", {"id": "NOCAPNOCAPX", "w": 320, "h": 180, "fps": 10, "cc": "en"}))
    sid = st.get("sid", "")
    r = call("GET", "/api/yt/s/%s/cc.vtt" % sid, token=None)
    st = dict(js(call("GET", "/api/yt/status?sid=" + sid)), sid=sid)
    check(r[0] == 404 and st.get("cc") is None and st.get("cc_state") == "none", "a video without captions: 404, cc null")
    n_before = open(os.path.join(tmp, "args.log")).read().count("\n")
    end = time.time() + 60
    while time.time() < end and js(call("GET", "/api/yt/status?sid=" + st["sid"])).get("state") != "done":
        time.sleep(0.2)
    os.remove(B.yt_cc_path("CAPCAPCAPCA", "en"))
    st = js(call("POST", "/api/yt/start", {"id": "CAPCAPCAPCA", "w": 320, "h": 180, "fps": 10, "cc": "en", "t": 1}))
    r = call("GET", st.get("cc") or "/x", token=None)
    check(r[0] == 200 and "hello world" in r[1].decode(), "a later start: captions again (%d)" % r[0])
    check(open(os.path.join(tmp, "args.log")).read().count("\n") == n_before,
          "a later start of the same video: yt-dlp not asked again (its answer is kept)")
    srv_cc.shutdown()

    # ---- stop: the Kobo closes the video -> ffmpeg stops at once; seeks replace the old transcode
    srv_slow, slow_base = slow_server({"/v": video, "/a": audio or video}, 60 * 1024)
    slow = {"id": "x", "duration": 60, "requested_formats": [
        {"url": slow_base + "/v", "http_headers": {"User-Agent": "test"}, "vcodec": "avc1", "acodec": "none"}]}
    if audio:
        slow["requested_formats"].append({"url": slow_base + "/a", "http_headers": {}, "vcodec": "none", "acodec": "mp4a"})
    for vid in ("STOPSTOPSTO", "SEEKSEEKSEE", "OTHERVIDEO1", "OTHERVIDEO2", "OTHERVIDEO3"):
        with open(os.path.join(tmp, "info-%s.json" % vid), "w") as f:
            json.dump(slow, f)
    st = js(call("POST", "/api/yt/start", {"id": "STOPSTOPSTO", "w": 320, "h": 180}))
    j = B._yt.get(st.get("sid"), {}).get("job", {})
    time.sleep(0.5)
    check(st.get("state") == "transcoding" and len(alive(j)) == (2 if audio else 1),
          "slow source: transcoding, %d ffmpeg running (%d)" % (2 if audio else 1, len(alive(j))))
    t0 = time.time()
    r = call("POST", "/api/yt/stop", {"sid": st["sid"]})
    ok = wait_dead(j)
    print("stop: ffmpeg gone %.2f s after /api/yt/stop" % (time.time() - t0))
    check(r[0] == 200 and js(r).get("stopped") is True and ok, "stop: ffmpeg killed at once (%s)" % r[1][:80])
    time.sleep(0.3)
    check(not [f for f in os.listdir(B.YT_DIR) if f.startswith("STOPSTOPSTO") and ".part" in f], "stop: unfinished files removed")
    check(call("GET", st["video"], token=None)[0] == 404, "stop: the session is gone")
    check(call("POST", "/api/yt/stop", {"sid": st["sid"]})[0] == 400, "stop twice -> 400")
    check(call("POST", "/api/yt/stop", {"sid": "x"}, token=None)[0] == 401, "stop needs the token")
    # stop while yt-dlp is still looking
    with open(os.path.join(tmp, "info-SLOWSLOWSLO.json"), "w") as f:
        json.dump(slow, f)
    st = js(call("POST", "/api/yt/start", {"id": "SLOWSLOWSLO", "w": 320, "h": 180, "wait": 0}))
    j = B._yt.get(st.get("sid"), {}).get("job", {})
    time.sleep(0.3)
    check(st.get("state") == "resolving" and len(alive(j)) == 1, "yt-dlp running")
    call("POST", "/api/yt/stop", {"sid": st["sid"]})
    check(wait_dead(j) and j.get("state") == "stopped", "stop while yt-dlp looks: yt-dlp killed (%s)" % j.get("state"))
    # a seek: the new start replaces the old session
    st1 = js(call("POST", "/api/yt/start", {"id": "SEEKSEEKSEE", "w": 320, "h": 180}))
    j1 = B._yt.get(st1.get("sid"), {}).get("job", {})
    time.sleep(0.3)
    t0 = time.time()
    st2 = js(call("POST", "/api/yt/start", {"id": "SEEKSEEKSEE", "w": 320, "h": 180, "t": 4, "replaces": st1["sid"]}))
    j2 = B._yt.get(st2.get("sid"), {}).get("job", {})
    check(st2.get("replaced") is True and wait_dead(j1) and j1.get("state") == "stopped",
          "replaces: the old transcode stopped (%s, %s)" % (st2.get("replaced"), j1.get("state")))
    check(st2.get("start") == 4 and j2.get("state") == "transcoding" and alive(j2), "replaces: the new one runs from 4 s")
    check(st1["sid"] not in B._yt, "replaces: the old session is gone")
    # an old Kobo (no replaces) seeks twice: the first seek's transcode is stopped by the second
    st3 = js(call("POST", "/api/yt/start", {"id": "SEEKSEEKSEE", "w": 320, "h": 180, "t": 6}))
    check(st3.get("replaced") is True and wait_dead(j2), "a new seek without replaces stops the older seek's transcode")
    # restarts of one video don't count toward "two videos at once"; a third video does
    sa = js(call("POST", "/api/yt/start", {"id": "OTHERVIDEO1", "w": 320, "h": 180}))
    r = call("POST", "/api/yt/start", {"id": "OTHERVIDEO2", "w": 320, "h": 180})
    check(r[0] == 400 and b"two videos" in r[1], "two videos being prepared: a third one is refused")
    r = call("POST", "/api/yt/start", {"id": "SEEKSEEKSEE", "w": 320, "h": 180, "t": 7, "replaces": st3["sid"]})
    check(r[0] == 200, "a seek of a video already being prepared is not refused (%d %s)" % (r[0], r[1][:60]))
    r = call("POST", "/api/yt/start", {"id": "OTHERVIDEO3", "w": 320, "h": 180, "replaces": sa["sid"]})
    check(r[0] == 200, "replacing one of the two: the new video starts (%d %s)" % (r[0], r[1][:60]))
    with B._yt_lock:
        for jj in list(B._yt_jobs.values()):
            B.yt_job_stop(jj)
    srv_slow.shutdown()

    # ---- format ktvr-bw: a panel-ready 1-bit KTVR stream, header first, playable while it grows
    t0 = time.time()
    st = js(call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "w": 536, "h": 302, "format": "ktvr-bw"}))
    check(st.get("video", "").endswith("/v.ktvr") and st.get("format") == "ktvr-bw", "ktvr: video path ends in v.ktvr")
    r = call("GET", st.get("video", "/x"), token=None)
    grow = r[1]
    import struct
    n0, i0 = struct.unpack_from("<II", grow, 24) if len(grow) >= 64 else (-1, -1)
    w0, h0 = struct.unpack_from("<HH", grow, 8) if len(grow) >= 64 else (0, 0)
    print("ktvr-bw: whole growing stream read %.2f s after start (%d bytes)" % (time.time() - t0, len(grow)))
    check(r[0] == 200 and grow[:4] == b"KTVR" and n0 == 0 and i0 == 0 and (w0, h0) == (536, 302),
          "ktvr: growing stream: header first, frame count 0, the player's size (%r %s %s)" % (grow[:4], n0, (w0, h0)))
    recs, at = 0, 64
    while at + 16 <= len(grow):
        sz = struct.unpack_from("<I", grow, at)[0]
        if sz < 16 or at + sz > len(grow):
            break
        recs += 1
        at += sz
    check(at == len(grow) and recs >= dur * 8 * 0.8, "ktvr: %d whole records at 8 fps, nothing after them" % recs)
    end = time.time() + 120
    while time.time() < end and js(call("GET", "/api/yt/status?sid=" + st["sid"])).get("state") != "done":
        time.sleep(0.2)
    st2 = js(call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "w": 536, "h": 302, "format": "ktvr-bw"}))
    r = call("GET", st2["video"], token=None)
    fin = r[1]
    nf, ifo = struct.unpack_from("<II", fin, 24) if len(fin) >= 64 else (-1, -1)
    check(r[0] == 200 and nf == recs and ifo == len(grow) and fin[64:len(grow)] == grow[64:],
          "ktvr finished: the same records with frame count and index (%s %s)" % (nf, ifo))
    r = call("GET", st2["video"], token=None, hdr={"Range": "bytes=64-79"})
    check(r[0] == 206 and r[1] == fin[64:80], "ktvr finished: Range")
    check(call("GET", st2["video"].replace("v.ktvr", "v.mp4"), token=None)[0] == 404, "ktvr session: no v.mp4")
    check(call("POST", "/api/yt/start", {"id": "dQw4w9WgXcQ", "format": "gif"})[0] == 400, "unknown format -> 400")
    kt = os.environ.get("KT_TEST_KTVDEC")
    if kt:
        # a stream that really grows (its source comes at ~1/4 of real time... 2.5 s for the clip) through
        # ktvdec's own http input, then the finished file
        srv_g, g_base = slow_server({"/v": video}, os.path.getsize(video) / 2.5)
        with open(os.path.join(tmp, "info-KTVRGROWING.json"), "w") as f:
            json.dump({"duration": dur, "requested_formats": [{"url": g_base + "/v", "vcodec": "avc1", "acodec": "none"}]}, f)
        st3 = js(call("POST", "/api/yt/start", {"id": "KTVRGROWING", "w": 320, "h": 180, "format": "ktvr-bw", "sound": 0}))
        for label, path, w, h in (("growing", st3["video"], 320, 180), ("finished", st2["video"], 536, 302)):
            t0 = time.time()
            r = subprocess.run(shlex.split(kt) + ["--bench", "-w", str(w), "-h", str(h), "-f", "y8", base + path],
                               capture_output=True, timeout=600)
            out = r.stdout.decode()
            took = time.time() - t0
            print("ktvdec KTVR over the bridge (%s, %.1f s): %s" % (label, took, " | ".join(out.strip().splitlines())))
            got = int((out.split("frames ")[1].split(",")[0]) if "frames " in out else -1)
            check(r.returncode == 0 and got == recs and (label == "finished" or took > 1.5),
                  "ktvdec plays the %s KTVR stream: %d frames (want %d) in %.1f s" % (label, got, recs, took))
        srv_g.shutdown()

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
            got = int((out.split("frames ")[1].split(",")[0]) if "frames " in out else -1)
            check(r.returncode == 0 and abs(got - round(dur * 10)) <= 2, "ktvdec plays the %s stream: %d frames (%s)" % (
                label, got, out[:80]))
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
