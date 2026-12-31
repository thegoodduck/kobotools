-- Start-up bench of the Native engine: time from "play" (S:load) to ktvdec being started (V.start, the first
-- request for the video's frames), with kt_youtube's real session code (ktyt_player.lua: CDP pipe, status
-- poll, fast start) against stand-ins:
--   * Chromium: fake_cdp.py with FAKE_CDP_START_MS (Chromium's start before DevTools answers) and
--     FAKE_CDP_NAT=1 (the page finds the addresses FAKE_CDP_RESOLVE_MS after kt.load);
--   * the PC bridge: fake_bridge.py = the real tools/cc-bridge.py with a fake yt-dlp (FAKE_YTDLP_S) on the
--     test clip, really transcoded by ffmpeg; also timed: its first video bytes (what ktvdec waits for);
--   * ktvdec: a Lua stand-in that records when it is started.
-- Run from the repo root: luajit apps/kt_youtube.koplugin/sctest/faststart_bench.lua [runs] [start_ms] [resolve_ms]
-- (defaults 3 runs, 8000 ms, 1500 ms: the Kobo's real Chromium start is 30-90 s per the round-36 brief, scaled
-- down here; the results are additive, so the real figure is start + resolve + the poll's step).
local ffi = require("ffi")
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
local plugin = here .. "/.."
package.path = plugin .. "/?.lua;" .. here .. "/?.lua;" .. package.path
local K = dofile(here .. "/kostubs.lua")
local now, sleep = K.now, K.sleep
pcall(ffi.cdef, [[ int setenv(const char *, const char *, int); ]])
local C = ffi.C

local RUNS = tonumber(arg[1] or "3")
local START_MS = tonumber(arg[2] or "8000")
local RESOLVE_MS = tonumber(arg[3] or "1500")
local CLIP = os.getenv("BENCH_CLIP") or "/home/claude/kt-swarm/media/h264_480p.mp4"

local started_at
package.loaded["ktvideo"] = { available = function() return true end, caFile = function() return nil end,
    start = function(o)
        started_at = started_at or now()
        local h = { o = o }
        function h:status() return { state = "playing", pos = 0, dur = 0 } end
        function h:stop() end
        return h
    end }
package.loaded["device"] = { screen = { isBGRFrameBuffer = function() return true end } }
local P = require("ktyt_player")

C.setenv("KT_CHROMIUM_SH", here .. "/fake_chromium.sh", 1)
C.setenv("FAKE_CDP_NAT", "1", 1)
C.setenv("FAKE_CDP_START_MS", tostring(START_MS), 1)
C.setenv("FAKE_CDP_RESOLVE_MS", tostring(RESOLVE_MS), 1)
C.setenv("KT_YOUTUBE_TMP", os.tmpname() .. ".cr", 1)

local function sh(cmd) local f = io.popen(cmd); local o = f:read("*a"); f:close(); return o end
local tmpd = sh("mktemp -d"):gsub("%s+$", "")
local function curlHttp(url, method, headers, body, timeout)
    local a = { "curl -s -m " .. (timeout or 2), "-X " .. method, "-w '\\n%{http_code}'" }
    for k, v in pairs(headers or {}) do a[#a + 1] = "-H '" .. k .. ": " .. v .. "'" end
    if body then
        local f = io.open(tmpd .. "/body.json", "w"); f:write(body); f:close()
        a[#a + 1] = "--data-binary @" .. tmpd .. "/body.json"
    end
    a[#a + 1] = "'" .. url .. "'"
    local out = sh(table.concat(a, " "))
    local text, code = out:match("^(.*)\n(%d+)$")
    code = tonumber(code)
    if not code or code == 0 then return nil, "no answer" end
    return code, text
end
local store = function(t) return { get = function(_, k, d) local v = t[k]; if v == nil then return d end return v end } end

local function session(o)
    local s = P.new({ W = 1072, H = 1448, native = true, direct = true, audio = false, store = store(o.settings or {}),
        addr_cache = o.file, bridge = o.bridge or false, http = curlHttp })
    s:applyGeometry(P.geometry("normal", 1072, 1448))
    s.nat_fmt = "bgrx"
    s:setQuality("small")
    return s
end
local function waitFor(s, cond, secs)
    local t_end = now() + secs
    while not cond() and now() < t_end do s:poll(); sleep(0.01) end
    return cond()
end
local function stopAll(s)
    local done = false
    s:stop(function() done = true end)
    local t_end = now() + 5
    while not done and now() < t_end do if s.cdp then s.cdp:poll() end; sleep(0.02) end
end
local function median(t) table.sort(t); return t[math.floor((#t + 1) / 2)] end
local ID = "dQw4w9WgXcQ"
local res = { cold = {}, warm = {}, cached = {}, bridge = {}, bridge_bytes = {} }

for run = 1, RUNS do
    local file = tmpd .. "/addr" .. run .. ".json"
    -- before, Chromium not running (no pre-warm, or it died): load -> Chromium start -> page -> kt.N -> ktvdec
    started_at = nil
    local s = session({ file = file })
    local t0 = now()
    s:load(ID, 0)
    assert(waitFor(s, function() return started_at ~= nil end, START_MS / 1000 + 30), "cold: ktvdec never started: " .. tostring(s.stage))
    res.cold[#res.cold + 1] = started_at - t0
    -- before, Chromium already running (pre-warmed): load -> page -> kt.N -> ktvdec
    s:natStop(); s.nat_n = nil
    started_at = nil
    t0 = now()
    s:load("otherVideo1", 0)
    assert(waitFor(s, function() return started_at ~= nil end, 30), "warm")
    res.warm[#res.warm + 1] = started_at - t0
    stopAll(s)
    -- after: the same video again (another session: the app reopened), addresses from the file
    started_at = nil
    local s2 = session({ file = file })
    t0 = now()
    s2:load(ID, 0)
    assert(started_at and s2.fast and s2.fast.via == "cache" and not s2.cdp, "cached: no fast start")
    res.cached[#res.cached + 1] = started_at - t0
    s2:natStop()
end

-- after: PC transcode (bridge answers; Chromium never started)
local bp = io.popen("python3 -I " .. here .. "/fake_bridge.py " .. CLIP .. " > " .. tmpd .. "/bridge.txt 2>" .. tmpd .. "/bridge.err", "w")
local port, token
for _ = 1, 100 do
    local f = io.open(tmpd .. "/bridge.txt", "r")
    local t = f and f:read("*a") or ""
    if f then f:close() end
    port, token = t:match("PORT (%d+) TOKEN (%S+)")
    if port then break end
    sleep(0.1)
end
assert(port, "fake bridge did not start")
for run = 1, RUNS do
    started_at = nil
    local s = session({ settings = { yt_pc_transcode = true }, bridge = { host = "127.0.0.1", port = tonumber(port), token = token } })
    local id = string.format("bench%06d", run) -- a new video each run: nothing transcoded yet
    local t0 = now()
    s:load(id, 0)
    assert(started_at and s.fast and s.fast.via == "bridge" and not s.cdp, "bridge: no fast start")
    res.bridge[#res.bridge + 1] = started_at - t0
    -- what ktvdec then waits for: the first bytes of the PC's transcode
    local u = s.nat.o.url
    local tt = tonumber(sh("curl -s -m 60 -o /dev/null -w '%{time_starttransfer}' '" .. u .. "'"))
    res.bridge_bytes[#res.bridge_bytes + 1] = (started_at - t0) + (tt or 0)
    s:natStop()
end
bp:close()
os.execute("rm -rf " .. tmpd)

local function fmt(t) local o = {}; for i, v in ipairs(t) do o[i] = string.format("%.3f", v) end; return table.concat(o, " ") end
print(string.format("fake Chromium start %d ms, address lookup %d ms, %d runs (median, then each run, seconds)", START_MS, RESOLVE_MS, RUNS))
print(string.format("before, Chromium not running : %.3f  (%s)", median(res.cold), fmt(res.cold)))
print(string.format("before, Chromium pre-warmed  : %.3f  (%s)", median(res.warm), fmt(res.warm)))
print(string.format("after, saved addresses       : %.3f  (%s)", median(res.cached), fmt(res.cached)))
print(string.format("after, PC transcode (start)  : %.3f  (%s)", median(res.bridge), fmt(res.bridge)))
print(string.format("  + PC's first video bytes   : %.3f  (%s)  [fake yt-dlp %s s + ffmpeg]", median(res.bridge_bytes), fmt(res.bridge_bytes),
    os.getenv("FAKE_YTDLP_S") or "0.3"))
