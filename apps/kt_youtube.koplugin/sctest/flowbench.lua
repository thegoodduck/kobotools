-- Screencast flow bench: kt_youtube's real Chromium session code (ktyt_player.lua: CDP pipe transport,
-- Page.screencastFrame handler, startScreencast / ackFrame, P.newFlow) against fake_cdp.py, a stand-in
-- for Chromium 150's screencast (3 frames in flight, capture on ack, real JPEG frames from a test clip).
-- The player side copies PlayerView:frameTick's screencast path and App.tick's wake-up rule; the panel
-- is a timer (the mode's interval) and the Kobo's decode / present costs are busy-waits.
--
-- Run from the repo root (plain LuaJIT, Python 3 + Pillow):
--   luajit apps/kt_youtube.koplugin/sctest/flowbench.lua <auto|early|early2|classic> <interval_s> <seconds> <frames_dir>
-- env: BENCH_DEC_MS (device decode+colour+upscale, default 18), BENCH_PRES_MS (blit+submit, default 4),
--      BENCH_TJ (path of a libturbojpeg.so: also really decode each frame), BENCH_Q (JPEG quality, 64),
--      FAKE_CDP_* (see fake_cdp.py). Prints one "RESULT" line of numbers.
local ffi = require("ffi")
local bit = require("bit")
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
local plugin = here .. "/.."
package.path = plugin .. "/?.lua;" .. package.path

local MODE = arg[1] or "early"
local IV = tonumber(arg[2] or "0.12")
local SECS = tonumber(arg[3] or "8")
local FRAMES = arg[4] or error("frames dir")
local DEC_MS = tonumber(os.getenv("BENCH_DEC_MS") or "18")
local PRES_MS = tonumber(os.getenv("BENCH_PRES_MS") or "4")
local QUAL = tonumber(os.getenv("BENCH_Q") or "64")

local K = dofile(here .. "/kostubs.lua") -- KOReader stand-ins (pipe/fork, JSON, logger...)
local C = ffi.C
local now, sleep = K.now, K.sleep
local function spin(ms) local t = now() + ms / 1000; while now() < t do end end
pcall(ffi.cdef, [[ int setenv(const char *, const char *, int); ]])

local tj, tjh, dst
if os.getenv("BENCH_TJ") then
    ffi.cdef[[ void *tj3Init(int); int tj3Set(void *, int, int); int tj3Get(void *, int);
        int tj3DecompressHeader(void *, const unsigned char *, size_t);
        int tj3Decompress8(void *, const unsigned char *, size_t, unsigned char *, int, int); ]]
    tj = ffi.load(os.getenv("BENCH_TJ"))
    tjh = tj.tj3Init(1)
    tj.tj3Set(tjh, 9, 1); tj.tj3Set(tjh, 10, 1) -- FASTUPSAMPLE, FASTDCT, as ktyt_eink
    dst = ffi.new("uint8_t[?]", 1072 * 1448 * 4)
end
-- base64 (mime.unb64 stand-in)
local B64 = ffi.new("uint8_t[256]")
do local a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; for i = 1, 64 do B64[a:byte(i)] = i - 1 end end
local b64out = ffi.new("uint8_t[?]", 4194304)
local function unb64(s)
    local p, n, o = ffi.cast("const uint8_t*", s), #s, 0
    while n > 0 and s:byte(n) == 61 do n = n - 1 end
    local i = 0
    while i + 3 < n do
        local v = bit.bor(bit.lshift(B64[p[i]], 18), bit.lshift(B64[p[i + 1]], 12), bit.lshift(B64[p[i + 2]], 6), B64[p[i + 3]])
        b64out[o], b64out[o + 1], b64out[o + 2] = bit.rshift(v, 16), bit.band(bit.rshift(v, 8), 255), bit.band(v, 255)
        o, i = o + 3, i + 4
    end
    local r = n - i
    if r >= 2 then
        local v = bit.bor(bit.lshift(B64[p[i]], 18), bit.lshift(B64[p[i + 1]], 12), r == 3 and bit.lshift(B64[p[i + 2]], 6) or 0)
        b64out[o] = bit.rshift(v, 16); o = o + 1
        if r == 3 then b64out[o] = bit.band(bit.rshift(v, 8), 255); o = o + 1 end
    end
    return b64out, o
end

---------------------------------------------------------------------------------------------- session
local P = require("ktyt_player")
local log_path = os.tmpname()
-- CDP:start setenv()s its env table in the child; fake_cdp.py reads these
C.setenv("KT_CHROMIUM_SH", here .. "/fake_chromium.sh", 1)
C.setenv("FAKE_CDP_FRAMES", FRAMES, 1)
C.setenv("FAKE_CDP_LOG", log_path, 1)
local S = P.new({ W = 1072, H = 1448 })
assert(S:start(), "start")
local t_end = now() + 20
while S.state ~= "ready" and now() < t_end do S:poll(); sleep(0.01) end
assert(S.state == "ready", "fake Chromium did not get ready: " .. tostring(S.state) .. " " .. tostring(S.stage))
S:startScreencast(QUAL, true)

---------------------------------------------------------------------------------------------- player (frameTick copy)
local flow = P.newFlow(MODE)
local eng = { last_present = 0, frames = 0 }
local function readyIn() return IV - (now() - eng.last_present) end
local pending
local st = { shown = 0, dec = 0, waste = 0, age = 0, ages = {}, gaps = 0, maxgap = 0, tj_ms = 0, tj_n = 0, ticks = 0 }
local t0 = now()
local t_meas = t0 + 1.5 -- warm-up
local last_show

local function maybeAck()
    -- (also with nothing held: the flow control has a starvation check)
    local ri = readyIn()
    flow:maybeAck(S, now(), ri, IV, S.frame ~= nil or pending ~= nil, eng.frames, true)
end

local function frameTick()
    local f = S.frame
    flow:observe(S, f, readyIn(), pending ~= nil)
    maybeAck()
    if f then
        S.frame = nil
        local buf, n = unb64(f.data)
        if tj then
            local a = now()
            if tj.tj3DecompressHeader(tjh, buf, n) < 0 then error("JPEG header") end
            local w, h = tj.tj3Get(tjh, 5), tj.tj3Get(tjh, 6)
            if tj.tj3Decompress8(tjh, buf, n, dst, w * 4, 3) < 0 then error("JPEG decode") end
            st.tj_ms, st.tj_n = st.tj_ms + (now() - a) * 1000, st.tj_n + 1
        end
        spin(DEC_MS)
        if pending and now() > t_meas then st.waste = st.waste + 1 end
        pending = { cap = f.meta and f.meta.timestamp or f.rt }
        if now() > t_meas then st.dec = st.dec + 1 end
    end
    if pending and readyIn() <= 0 then
        spin(PRES_MS)
        local t = now()
        eng.last_present = t
        eng.frames = eng.frames + 1
        if t > t_meas then
            st.shown = st.shown + 1
            local age = t - pending.cap
            st.age = st.age + age
            st.ages[#st.ages + 1] = age
            if last_show then
                local g = t - last_show
                if g > st.maxgap then st.maxgap = g end
                if g > 0.5 then st.gaps = st.gaps + 1 end
            end
        end
        last_show = t
        pending = nil
        if flow.depth then maybeAck() end
    end
end

local function wakeIn() -- PlayerView:scWakeIn
    if not flow.depth then return nil end
    local t = now()
    local ri = readyIn()
    local a = flow:ackIn(S, t, ri, IV, S.frame ~= nil or pending ~= nil, eng.frames)
    local b = flow:arrivalIn(t)
    if b then b = math.max(b, 0.008) end
    if a and b then return math.min(a, b) end
    return a or b
end

local stop_at = t_meas + SECS
while now() < stop_at do
    S:poll()
    frameTick()
    st.ticks = st.ticks + 1
    -- App.tick
    local delay = 0.02
    if S.frame or pending then
        local r = readyIn()
        if r < delay then delay = math.max(0.001, r) end
    end
    local w = wakeIn()
    if w and w < delay then delay = math.max(0.001, w) end
    sleep(delay)
end
local secs = now() - t_meas

-- stop the fake peer: close its input, it writes its log and exits
local cdp = S.cdp
C.close(cdp.wfd); cdp.wfd = nil
local stv = ffi.new("int[1]")
for _ = 1, 300 do
    if C.waitpid(cdp.pid, stv, C.WNOHANG) == cdp.pid then break end
    sleep(0.01)
end
C.kill(-cdp.pid, 9)
C.waitpid(cdp.pid, stv, C.WNOHANG)

local lf = io.open(log_path, "r")
local L = lf and K.json.decode(lf:read("*a")) or {}
if lf then lf:close() end
os.remove(log_path)

table.sort(st.ages)
local function pct(p) return st.ages[math.max(1, math.floor(#st.ages * p + 0.5))] or 0 end
-- peer view inside the measuring window
local sent, acks = 0, 0
for _, x in ipairs(L.sent or {}) do if x.t > t_meas and x.t < stop_at then sent = sent + 1 end end
for _, x in ipairs(L.acks or {}) do if x.t > t_meas and x.t < stop_at then acks = acks + 1 end end
local ift = L.if_time or { 0, 0, 0, 0 }
local tot = 0
for _, v in ipairs(ift) do tot = tot + v end
local avg_if = 0
for i, v in ipairs(ift) do avg_if = avg_if + (i - 1) * v / math.max(tot, 1e-9) end
local enc = 0
for _, v in ipairs(L.enc_ms or {}) do enc = enc + v end
enc = enc / math.max(1, #(L.enc_ms or {}))
print(string.format("RESULT mode=%s iv=%.2f fps=%.2f shown=%d decoded=%d wasted=%d age_ms=%.0f age_p90_ms=%.0f cap_lat_ms=%.0f "
    .. "sent/s=%.2f acks/s=%.2f in_flight_avg=%.2f in_flight_max=%d bad_acks=%d gaps>0.5s=%d maxgap_ms=%.0f peer_enc_ms=%.0f ticks/s=%.0f tj_ms=%.2f unacked_end=%d ahead=%s",
    MODE, IV, st.shown / secs, st.shown, st.dec, st.waste, st.shown > 0 and st.age / st.shown * 1000 or 0, pct(0.9) * 1000,
    (flow.cap_lat or 0) * 1000, sent / secs, acks / secs, avg_if, L.max_in_flight or -1, L.bad_acks or -1, st.gaps, st.maxgap * 1000, enc,
    st.ticks / secs, st.tj_n > 0 and st.tj_ms / st.tj_n or 0, #(L.sent or {}) - (#(L.acks or {}) - (L.stale_acks or 0)), tostring(flow:ahead() or "?")))
