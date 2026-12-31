-- ktvideo micro-benchmark (no KOReader, no ktvdec): the KOReader-side cost of the native engine.
--   luajit apps/kt_video.koplugin/bench.lua [copy|poll|sched]   (default: all three)
-- copy : one take() of a new picture, the old take (before round 36) vs the current one, real sizes
-- poll : one look while ktvdec has nothing new (old: pooled-buffer key + take; new: fresh())
-- sched: a simulated second of playback (virtual time, the real ktvideo code on a fake writer):
--        player wake-ups per second, pictures shown and the delay from a picture's completion to its take,
--        old policy (look every 1 ms) vs waitDelay().
-- Timings are x86 and relative only; the Kobo's Cortex-A53 is several times slower.
local ffi = require("ffi")
pcall(ffi.cdef, [[
int open(const char *, int, ...); int close(int); int kill(int, int); int getpid(void);
void *mmap(void *, size_t, int, int, int, long); int ftruncate(int, long);
struct kt_ts { long tv_sec; long tv_nsec; }; int clock_gettime(int, struct kt_ts *);
]])
package.loaded["ffi/posix_h"] = true
package.loaded["logger"] = { info = function() end, warn = function() end, err = function() end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function() return nil end, currentdir = function() return "." end }
package.path = "apps/kt_video.koplugin/?.lua;" .. package.path
local V = require("ktvideo")
local C = ffi.C
local HDR = 128
local ts = ffi.new("struct kt_ts")
local function now() C.clock_gettime(1, ts); return tonumber(ts.tv_sec) + tonumber(ts.tv_nsec) * 1e-9 end

-- the take() of commit 6f7213a, verbatim
local function i64(p) return tonumber(ffi.cast("const int64_t*", p)[0]) end
local function oldTake(self, bb)
    if not self:map() then return nil end
    local seq = ffi.cast("const volatile uint32_t*", self.m + 24)
    local dst = ffi.cast("uint8_t*", bb.data)
    local dstride = tonumber(bb.stride)
    local rowb = math.min(self.w * self.bpp, dstride, self.stride)
    local rows = math.min(self.h, bb:getHeight())
    for _ = 1, 20 do
        local s1 = seq[0]
        if s1 == self.last then return nil end
        if s1 % 2 == 0 then
            local src = self.m + HDR
            if dstride == self.stride then
                ffi.copy(dst, src, self.stride * rows)
            else
                for y = 0, rows - 1 do ffi.copy(dst + y * dstride, src + y * self.stride, rowb) end
            end
            if seq[0] == s1 then
                self.last = s1
                return i64(self.m + 32) / 1e6
            end
        end
    end
    return nil
end
-- kt_youtube's Dec:buffer (ktyt_eink.lua) as the old poll path called it on every look
local function decBuffer(pool, w, h, bbtype, keep)
    local key = w .. "x" .. h .. ":" .. bbtype
    local list = pool[key]
    if not list then list = {}; pool[key] = list end
    for _, b in ipairs(list) do if b ~= keep then return b end end
    local b = { w = w, h = h }
    list[#list + 1] = b
    return b
end

local dir = os.tmpname(); os.remove(dir); os.execute("mkdir -p " .. dir)
local function writer(w, h, bpp)
    local path = dir .. "/" .. w .. "x" .. h .. "x" .. bpp .. ".shm"
    local stride = (w * bpp + 15) - (w * bpp + 15) % 16
    local size = HDR + stride * h
    local fd = C.open(path, 66, 384)
    assert(fd >= 0 and C.ftruncate(fd, size) == 0)
    local m = ffi.cast("uint8_t*", C.mmap(nil, size, 3, 1, fd, 0))
    C.close(fd)
    ffi.fill(m + HDR, stride * h, 0x55)
    local u = ffi.cast("uint32_t*", m)
    u[0], u[1], u[2], u[3], u[4], u[5] = 0x4656544b, 2, w, h, stride, bpp == 1 and 2 or 0
    return { m = m, u = u, path = path, stride = stride }
end
local function handle(W, w, h, bpp) local x = setmetatable({ shm = W.path, w = w, h = h, bpp = bpp, last = 0 }, V.H); assert(x:map()); return x end
local function bb(w, h, bpp)
    local stride = w * bpp
    return { data = ffi.new("uint8_t[?]", stride * h), stride = stride, getHeight = function() return h end }
end
local function median(t) table.sort(t); return t[math.floor(#t / 2) + 1] end

local what = arg[1]
local SIZES = { { 1072, 604, 4 }, { 1072, 1448, 4 }, { 536, 302, 4 }, { 357, 201, 4 }, { 1072, 604, 1 }, { 536, 302, 1 } }

if not what or what == "copy" then
    print("copy: one take() of a new picture (median of 5 runs; us per take, bytes of Lua garbage per take)")
    print(string.format("  %-14s %-6s %10s %10s %8s %8s", "size", "stride", "old us", "new us", "old B", "new B"))
    for _, s in ipairs(SIZES) do
        local w, h, bpp = s[1], s[2], s[3]
        local W = writer(w, h, bpp)
        local b = bb(w, h, bpp)
        local res = {}
        for _, which in ipairs({ "old", "new" }) do
            local hd = handle(W, w, h, bpp)
            local f = which == "old" and oldTake or V.H.take
            local iters = math.max(50, math.floor(4e8 / (W.stride * h)))
            local times, garb = {}, {}
            for _ = 1, 5 do
                collectgarbage(); collectgarbage("stop")
                local k0 = collectgarbage("count")
                local t0 = now()
                for _ = 1, iters do
                    W.u[6] = W.u[6] + 2 -- a new picture
                    if not f(hd, b, 0) then error("no picture") end
                end
                local t1 = now()
                garb[#garb + 1] = (collectgarbage("count") - k0) * 1024 / iters
                collectgarbage("restart")
                times[#times + 1] = (t1 - t0) / iters * 1e6
            end
            res[which] = { median(times), median(garb) }
        end
        print(string.format("  %-14s %-6s %10.1f %10.1f %8.0f %8.0f", w .. "x" .. h .. "x" .. bpp,
            W.stride == w * bpp and "same" or "rows", res.old[1], res.new[1], res.old[2], res.new[2]))
    end
end

if not what or what == "poll" then
    print("poll: one look while there is no new picture (median of 5 runs of 200000 looks)")
    local w, h, bpp = 536, 302, 4
    local W = writer(w, h, bpp)
    local res = {}
    for _, which in ipairs({ "old", "new" }) do
        local hd = handle(W, w, h, bpp)
        local pool, keep = {}, nil
        local times, garb = {}, {}
        for _ = 1, 5 do
            collectgarbage(); collectgarbage("stop")
            local k0 = collectgarbage("count")
            local t0 = now()
            for _ = 1, 200000 do
                if which == "old" then
                    local buf = decBuffer(pool, w, h, 5, keep)
                    buf.data, buf.stride, buf.getHeight = buf.data or ffi.new("uint8_t[?]", w * h * bpp), w * bpp, buf.getHeight or function() return h end
                    oldTake(hd, buf)
                else
                    hd:fresh(0)
                end
            end
            local t1 = now()
            garb[#garb + 1] = (collectgarbage("count") - k0) * 1024 / 200000
            collectgarbage("restart")
            times[#times + 1] = (t1 - t0) / 200000 * 1e9
        end
        res[which] = { median(times), median(garb) }
    end
    print(string.format("  old: %.0f ns, %.0f B garbage per look; new: %.0f ns, %.0f B", res.old[1], res.old[2], res.new[1], res.new[2]))
end

if not what or what == "sched" then
    -- virtual time. ktvdec: a picture every P s (its write takes WR s, seq odd meanwhile), its clock
    -- header refreshed every 20 ms. Player: panel interval I, takes when readyIn <= LEAD, processing PROC.
    print("sched: 10 simulated seconds per case; wake-ups/s, pictures shown/s, mean delay picture done -> taken")
    print(string.format("  %-34s %8s %8s %8s | %8s %8s %8s", "case", "old wk/s", "shown/s", "late ms", "new wk/s", "shown/s", "late ms"))
    local function sim(policy, I, P, WR, playing)
        local W = writer(64, 4, 4)
        local hd = handle(W, 64, 4, 4)
        local b = bb(64, 4, 4)
        W.u[11] = playing and 1 or 2
        local LEAD, PROC = 0.02, 0.012
        local t, T = 0, 10
        local wakes, shown, late, nlate = 0, 0, 0, 0
        local last_present, pending_t = -1, nil
        local k = 0 -- pictures published so far
        local done_t = {} -- seq -> time the write finished
        local function writerAt(tt)
            if not playing then return end
            -- the state of the shm at time tt
            local kk = math.floor(tt / P)
            local start = kk * P
            local seq
            if tt < start + WR then seq = 2 * kk + 1 else seq = 2 * kk + 2; done_t[seq] = start + WR end
            if kk > k then
                W.u[18] = W.u[18] + (kk - k); k = kk
            end
            W.u[6] = seq
            ffi.cast("int64_t*", W.m + 32)[0] = math.floor(start * 1e6 + 0.5)
            ffi.cast("int64_t*", W.m + 56)[0] = math.floor((tt - (tt % 0.02)) * 1e6 + 0.5)
        end
        while t < T do
            wakes = wakes + 1
            writerAt(t)
            -- frameTick
            local readyIn = I - (t - last_present)
            if pending_t and readyIn <= 0 then last_present = t; pending_t = nil; shown = shown + 1; readyIn = I end
            local why
            if not pending_t and readyIn <= LEAD then
                local pts
                if policy == "old" then
                    pts = oldTake(hd, b)
                else
                    local ok
                    ok, why = hd:fresh(t)
                    if ok then pts, why = hd:take(b, t) end
                    if not pts then why = why or "same" end
                end
                if pts then
                    local d = done_t[hd.last]
                    if d then late = late + (t - d); nlate = nlate + 1 end
                    pending_t = t + PROC
                end
            end
            -- App.tick's delay
            local delay = 0.02
            local r = I - (t - last_present)
            if not pending_t then
                r = r - LEAD
                if policy == "new" and why and r < 0.002 then r = hd:waitDelay(t, why) end
            end
            if r < delay then delay = math.max(0.001, r) end
            if pending_t then delay = math.max(delay, pending_t - t) end -- processing runs inside the tick
            t = t + delay
        end
        return wakes / T, shown / T, nlate > 0 and late / nlate * 1000 or 0
    end
    local cases = {
        { "Flow (0.04 s), ktvdec 15 fps", 0.04, 1 / 15, 0.006, true },
        { "B&W stream (0.065 s), 15 fps", 0.065, 1 / 15, 0.006, true },
        { "Turbo colour (0.12 s), 15 fps", 0.12, 1 / 15, 0.006, true },
        { "Turbo colour, ktvdec only 6 fps", 0.12, 1 / 6, 0.015, true },
        { "Flow, ktvdec only 6 fps", 0.04, 1 / 6, 0.015, true },
        { "paused", 0.12, 1 / 15, 0.006, false },
    }
    for _, c in ipairs(cases) do
        local ow, os_, ol = sim("old", c[2], c[3], c[4], c[5])
        local nw, ns, nl = sim("new", c[2], c[3], c[4], c[5])
        print(string.format("  %-34s %8.0f %8.2f %8.1f | %8.0f %8.2f %8.1f", c[1], ow, os_, ol, nw, ns, nl))
    end
end
os.execute("rm -rf " .. dir)
