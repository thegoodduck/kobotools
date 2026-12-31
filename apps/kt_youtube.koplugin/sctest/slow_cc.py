#!/usr/bin/env python3
"""A slow stand-in for the PC bridge's caption track and status (faststart_test.lua), on 127.0.0.1.

  python3 -I slow_cc.py LOGFILE
Prints "PORT <port>", then serves until stdin closes. The session id picks the answer:
  /api/yt/s/SLOW.../cc.vtt   1.5 s, then a WebVTT track
  /api/yt/s/HANG.../cc.vtt   10 s (longer than the player waits), then a track
  /api/yt/s/NONE.../cc.vtt   404 at once
  /api/yt/status?sid=...     1 s, then {"state":"transcoding","duration":321}
Every request line is appended to LOGFILE. No request leaves the machine.
"""
import http.server
import sys
import threading
import time

VTT = ("WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nslow hello\n\n"
       "00:00:04.000 --> 00:00:06.000\nslow second\n").encode()
LOG = sys.argv[1]
lock = threading.Lock()


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            pass  # the player gave up already

    def do_GET(self):
        with lock, open(LOG, "a") as f:
            f.write(self.path + "\n")
        p = self.path
        if p.startswith("/api/yt/status"):
            time.sleep(1.0)
            return self.send(200, b'{"state":"transcoding","duration":321}', "application/json")
        if p.endswith("/cc.vtt") and "/SLOW" in p:
            time.sleep(1.5)
            return self.send(200, VTT, "text/vtt")
        if p.endswith("/cc.vtt") and "/HANG" in p:
            time.sleep(10)
            return self.send(200, VTT, "text/vtt")
        return self.send(404, b'{"error":"no captions"}', "application/json")


srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
srv.daemon_threads = True
print("PORT %d" % srv.server_address[1], flush=True)
threading.Thread(target=srv.serve_forever, daemon=True).start()
sys.stdin.read()
srv.shutdown()
