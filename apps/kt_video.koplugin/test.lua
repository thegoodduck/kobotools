-- ktvideo (the KOReader side of the native video engine): shared-memory header, seqlock reads, stride
-- handling and the "when to look again" timing, on a fake ktvdec writer (a file mapped read-write here).
-- Run from the repo root: luajit apps/kt_video.koplugin/test.lua
local ffi = require("ffi")
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

-- what ktvideo needs from KOReader, outside KOReader
pcall(ffi.cdef, [[
int open(const char *, int, ...); int close(int); int kill(int, int); int getpid(void);
void *mmap(void *, size_t, int, int, int, long); int ftruncate(int, long);
]])
package.loaded["ffi/posix_h"] = true
package.loaded["logger"] = { info = function() end, warn = function() end, err = function() end }
package.loaded["libs/libkoreader-lfs"] = { attributes = function() return nil end, currentdir = function() return "." end }
package.path = "apps/kt_video.koplugin/?.lua;" .. package.path
local V = require("ktvideo")
local C = ffi.C

-- a fake ktvdec: header v2 + stride * h picture bytes, mapped read-write
local HDR = 128
local function writer(path, w, h, bpp, fmt)
    local stride = (w * bpp + 15) - (w * bpp + 15) % 16
    local size = HDR + stride * h
    local fd = C.open(path, 66, 384) -- O_RDWR | O_CREAT, 0600
    assert(fd >= 0 and C.ftruncate(fd, size) == 0)
    local m = ffi.cast("uint8_t*", C.mmap(nil, size, 3, 1, fd, 0))
    C.close(fd)
    local W = { m = m, u = ffi.cast("uint32_t*", m), stride = stride, size = size }
    function W:header() local u = self.u; u[0], u[1], u[2], u[3], u[4], u[5] = 0x4656544b, 2, w, h, stride, fmt or 0 end
    function W:i64(off, v) ffi.cast("int64_t*", self.m + off)[0] = v end
    -- one picture: seq odd while writing, pixel (x, y) byte b = (x + 3 * y + k + b) % 251, pts in us
    function W:publish(k, pts_us, keep_odd)
        local u = self.u
        u[6] = u[6] + 1
        for y = 0, h - 1 do
            local row = self.m + HDR + y * stride
            for x = 0, w * bpp - 1 do row[x] = (x + 3 * y + k) % 251 end
            for x = w * bpp, stride - 1 do row[x] = 0xEE end -- padding: must never reach the picture
        end
        self:i64(32, pts_us)
        u[18] = u[18] + 1 -- frames shown
        if not keep_odd then u[6] = u[6] + 1 end
    end
    return W
end
local function bb(w, h, bpp, stride)
    stride = stride or w * bpp
    local data = ffi.new("uint8_t[?]", stride * h)
    return { data = data, stride = stride, getHeight = function() return h end, w = w, bpp = bpp }
end
local function sameAs(b, k, w, h, bpp)
    for y = 0, h - 1 do
        for x = 0, w * bpp - 1 do
            if b.data[y * b.stride + x] ~= (x + 3 * y + k) % 251 then return false, x, y end
        end
    end
    return true
end
local function handle(path, w, h, bpp) return setmetatable({ shm = path, w = w, h = h, bpp = bpp, last = 0 }, V.H) end

local dir = os.tmpname(); os.remove(dir); os.execute("mkdir -p " .. dir)

-- 1. header: no map before the magic is there; stride comes from the header
do
    local p = dir .. "/a.shm"
    local h = handle(p, 64, 8, 4)
    check(h:map() == false, "no file: not mapped")
    local W = writer(p, 64, 8, 4)
    check(h:map() == false, "no magic yet: not mapped")
    check(h:fresh(0) == false and select(2, h:fresh(0)) == "busy", "unmapped: fresh says busy")
    W:header()
    check(h:map() == true and h.stride == 256 and h.size == HDR + 256 * 8, "mapped, stride and size from the header")
    W.u[1] = 3
    local h2 = handle(p, 64, 8, 4)
    check(h2:map() == false, "wrong version: not mapped")
    W.u[1] = 2
end

-- 2. seqlock: initial black picture is not a new one; odd = busy; even + new = copied once
do
    local p = dir .. "/b.shm"
    local W = writer(p, 64, 8, 4); W:header()
    local h = handle(p, 64, 8, 4)
    local b = bb(64, 8, 4)
    local pts, why = h:take(b, 1)
    check(pts == nil and why == "same", "seq 0: nothing new")
    W:publish(5, 2500000, true) -- left half-written
    local ok, why2 = h:fresh(1)
    check(ok == false and why2 == "busy", "seq odd: fresh busy")
    pts, why = h:take(b, 1)
    check(pts == nil and why == "busy", "seq odd: take busy")
    W.u[6] = W.u[6] + 1 -- done
    check(h:fresh(1.5) == true and h.t_seen == 1.5, "new picture: fresh, first seen at 1.5")
    check(h:fresh(1.6) == true and h.t_seen == 1.5, "looked again: still first seen at 1.5")
    pts = h:take(b, 1.7)
    check(pts == 2.5, "take returns pts in seconds")
    check(sameAs(b, 5, 64, 8, 4), "picture copied (same stride: one copy)")
    pts, why = h:take(b, 1.8)
    check(pts == nil and why == "same", "taken already: same")
    check(h:fresh(1.8) == false, "taken already: not fresh")
    W:publish(9, 2566667)
    pts = h:take(b, 2)
    check(pts and math.abs(pts - 2.566667) < 1e-6 and sameAs(b, 9, 64, 8, 4), "next picture")
end

-- 3. strides differ (y8 at a width that is not a multiple of 16; rgb32 at 357 px): rows, no padding
for _, c in ipairs({ { 50, 6, 1 }, { 357, 5, 4 }, { 536, 4, 1 } }) do
    local w, hh, bpp = c[1], c[2], c[3]
    local p = dir .. "/c" .. w .. ".shm"
    local W = writer(p, w, hh, bpp, bpp == 1 and 2 or 0); W:header()
    local h = handle(p, w, hh, bpp)
    local b = bb(w, hh, bpp)
    check(h:map() and h.stride ~= b.stride, w .. "x" .. hh .. ": strides differ")
    W:publish(17, 1000)
    check(h:take(b, 0) == 0.001, w .. ": taken")
    check(sameAs(b, 17, w, hh, bpp), w .. ": rows copied, padding left out")
    -- a bigger destination stride (a BlitBuffer with its own padding)
    local b2 = bb(w, hh, bpp, w * bpp + 40)
    W:publish(23, 2000)
    check(h:take(b2, 0) == 0.002 and sameAs(b2, 23, w, hh, bpp), w .. ": into a wider stride")
    -- a shorter destination: only its rows
    local b3 = bb(w, hh - 1, bpp)
    W:publish(29, 3000)
    check(h:take(b3, 0) == 0.003 and sameAs(b3, 29, w, hh - 1, bpp), w .. ": into a shorter buffer")
end

-- 4. torn copy: the writer starts the next picture during the copy -> copy again, never a torn result
do
    local p = dir .. "/d.shm"
    local W = writer(p, 16, 2, 4); W:header()
    local h = handle(p, 16, 2, 4)
    h:map()
    local b = bb(16, 2, 4)
    W:publish(3, 4000)
    local reads = { 2, 3 }  -- first try: seq 2 before the copy, 3 after it (torn)
    local real = h.seqp
    h.seqp = setmetatable({}, { __index = function(_, i)
        local v = table.remove(reads, 1)
        if v then return v end
        return real[i]
    end })
    -- the writer finishes picture 2 (seq 4) before the second try
    W:publish(7, 5000)
    check(W.u[6] == 4, "writer at seq 4")
    local pts = h:take(b, 0)
    check(pts == 0.005 and h.last == 4 and sameAs(b, 7, 16, 2, 4), "torn first copy: retried, newest picture")
    -- torn and then odd: nil, busy (and not marked taken)
    W:publish(11, 6000, true) -- seq 5: being written
    reads = { 6, 7 }
    local pts2, why = h:take(b, 0)
    check(pts2 == nil and why == "busy" and h.last == 4, "torn then writing: busy, nothing taken")
    h.seqp = real
end

-- 5. waitDelay: when to look again
do
    local p = dir .. "/e.shm"
    local W = writer(p, 16, 2, 4); W:header()
    local h = handle(p, 16, 2, 4)
    check(h:waitDelay(0, "busy") == 0.02, "not mapped yet: normal poll")
    h:map()
    W.u[11] = 0
    check(h:waitDelay(0, "same") == 0.02, "opening: normal poll")
    W.u[11] = 2
    check(h:waitDelay(0, "same") == 0.02, "paused: normal poll (not every millisecond)")
    W.u[11] = 1
    check(h:waitDelay(0, "busy") == 0.002, "being written: 2 ms")
    check(h:waitDelay(0, "same") == 0.008, "no estimate yet: at most 8 ms")
    -- pictures 1/15 s apart in media time
    local b = bb(16, 2, 4)
    W:publish(1, 1000000); W:i64(56, 1000000)
    h:fresh(10.0); h:take(b, 10.0)
    W:publish(2, 1066667)
    h:fresh(10.07); h:take(b, 10.07)
    check(h.period and math.abs(h.period - 0.066667) < 1e-4, "period from pts / frames shown")
    W:i64(56, 1066667) -- ktvdec's clock: at the picture
    -- next one due at 10.07 + 0.0667 = 10.1367: right after the take, sleep the full 8 ms
    check(h:waitDelay(10.071, "same") == 0.008, "next picture far: 8 ms")
    -- 5 ms before due: wake ~2 ms before it
    W:i64(56, 1066667 + 61000)
    local d = h:waitDelay(10.1317, "same")
    check(math.abs(d - 0.003) < 2e-4, "5 ms before due: 3 ms (" .. d .. ")")
    -- overdue (ktvdec slower than its fps): look every 2 ms
    check(h:waitDelay(10.2, "same") == 0.002, "overdue: 2 ms")
    -- the clock bound alone: seen late (t_seen just now), but ktvdec's clock says the next is 4 ms away
    h.t_seen = 20.0
    W:i64(56, 1066667 + 62667)
    d = h:waitDelay(20.0, "same")
    check(math.abs(d - 0.002) < 2e-4, "clock bound wins when the picture was seen late (" .. d .. ")")
    -- a skipped picture (two shown between takes) still gives the right period
    W:publish(3, 1133333); W:publish(4, 1200000)
    h:take(b, 20.1)
    check(math.abs(h.period - 0.066667) < 1e-4, "period over two pictures")
    -- a seek jump (pts back) is ignored
    W:publish(5, 100000)
    h:take(b, 20.2)
    check(math.abs(h.period - 0.066667) < 1e-4, "seek back: period kept")
end

-- 6. y1 (1-bit packed shared picture) is unpacked into an 8-bit buffer: 0 / 255 per bit, MSB leftmost;
-- y8d / y8d16 are plain 8-bit pictures
do
    for _, w in ipairs({ 64, 61, 7 }) do
        local hh = 3
        local p = dir .. "/y1-" .. w .. ".shm"
        local rowb = math.floor((w + 7) / 8)
        local stride = (rowb + 15) - (rowb + 15) % 16
        local W = writer(p, rowb, hh, 1, 5) -- the fake writer's picture is rowb bytes wide
        W:header(); W.u[2], W.u[4] = w, stride
        check(W.stride == stride, "y1 stride: bytes of bits")
        local h = setmetatable({ shm = p, w = w, h = hh, bpp = V.BPP.y1, last = 0 }, V.H)
        W:publish(13, 7000)
        local b = bb(w, hh, 1, w + 3)
        check(h:take(b, 0) == 0.007 and h.fmt == 5, "y1 " .. w .. ": taken")
        local good = true
        for y = 0, hh - 1 do
            for x = 0, w - 1 do
                local byte = (math.floor(x / 8) + 3 * y + 13) % 251
                local want = bit.band(byte, bit.rshift(128, x % 8)) ~= 0 and 255 or 0
                if b.data[y * b.stride + x] ~= want then good = false end
            end
            for x = w, w + 2 do if b.data[y * b.stride + x] ~= 0 then good = false end end -- nothing past the row
        end
        check(good, "y1 " .. w .. ": bits unpacked to 0/255, MSB first")
    end
    check(V.BPP.y8d == 1 and V.BPP.y8d16 == 1 and V.BPP.y8 == 1 and V.BPP.bgrx == 4, "bytes per pixel per format")
end

os.execute("rm -rf " .. dir)
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
