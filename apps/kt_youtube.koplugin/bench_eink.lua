-- kt_youtube: per-stage timing of the e-ink frame pipeline (ktyt_eink.lua), plain LuaJIT, no KOReader libs.
--   luajit apps/kt_youtube.koplugin/bench_eink.lua                 time this version
--   luajit apps/kt_youtube.koplugin/bench_eink.lua old_ktyt_eink.lua   A/B: old and new in one process,
--       calls interleaved (old, new, new, old, ...), plus a byte-for-byte check of every output.
--   (old copy: git show <commit>:apps/kt_youtube.koplugin/ktyt_eink.lua > /tmp/old.lua)
-- Synthetic frames (smooth gradients + edges + grain) at capture size 536x302 and panel size 1072x604.
-- Decode (libturbojpeg) and the C blitter are not included: these are the stages written in Lua.
-- Timings are medians of single calls; use them to compare versions on the same machine only.
local ffi = require("ffi")

local BB = { TYPE_BB8 = 1, TYPE_BBRGB24 = 4, TYPE_BBRGB32 = 5 }
local Mt = {}
Mt.__index = Mt
function BB.new(w, h, t)
    t = t or BB.TYPE_BB8
    local bpp = t == BB.TYPE_BBRGB32 and 4 or 1
    return setmetatable({ w = w, h = h, t = t, bpp = bpp, stride = w * bpp, data = ffi.new("uint8_t[?]", w * bpp * h) }, Mt)
end
function Mt:getWidth() return self.w end
function Mt:getHeight() return self.h end
function Mt:getType() return self.t end
function Mt:free() end
function Mt:blitFrom(src, dx, dy, sx, sy, w, h)
    w, h = math.min(w, src.w - sx, self.w - dx), math.min(h, src.h - sy, self.h - dy)
    if w <= 0 or h <= 0 or sx < 0 or sy < 0 or dx < 0 or dy < 0 then return end
    if src.bpp ~= self.bpp then return end -- (grey frames onto the 32-bit screen: not timed here)
    for j = 0, h - 1 do
        ffi.copy(self.data + (dy + j) * self.stride + dx * self.bpp, src.data + (sy + j) * src.stride + sx * src.bpp, w * self.bpp)
    end
end
local realclock = os.clock
local fake
local util = { getTimestamp = function() return fake or realclock() end }
local Screen = { bb = BB.new(1072, 1448, BB.TYPE_BBRGB32) }
function Screen:isBGRFrameBuffer() return true end
function Screen:isColorEnabled() return true end
for _, k in ipairs({ "refreshA2", "refreshFast", "refreshFull", "refreshPartial" }) do Screen[k] = function() end end
package.loaded["ffi/blitbuffer"] = BB
package.loaded["ffi/util"] = util
package.loaded["device"] = { screen = Screen }
package.loaded["logger"] = { warn = function() end, info = function() end, dbg = function() end }
-- the pre-optimisation file needs this type even without libturbojpeg
if not pcall(ffi.typeof, "kt_tjscalingfactor") then ffi.cdef("typedef struct { int num; int denom; } kt_tjscalingfactor;") end

-- ktyt_eink.lua next to this file (run from the repo root, the plugin folder or anywhere by path)
local function here()
    local d = (arg and arg[0] or ""):match("^(.*/)")
    if d then return d end
    local f = io.open("ktyt_eink.lua")
    if f then f:close(); return "" end
    return "apps/kt_youtube.koplugin/"
end
local NEW = dofile(here() .. "ktyt_eink.lua")
local OLD = arg[1] and dofile(arg[1])

local seed = 7
local function rnd(k) seed = (seed * 1103515245 + 12345) % 2147483648; return math.floor(seed / 65536) % k end
local function frame(w, h, t, salt)
    local b = BB.new(w, h, t)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local cx, cy = (x - w * 0.4 - salt * 3) / w, (y - h * 0.5) / h
            local base = 128 + 100 * math.sin(cx * 9 + cy * 5) * math.cos(cy * 7 - salt * 0.2)
            local edge = (math.floor(x / 37 + salt * 0.3) % 5 == 0) and 90 or 0
            for k = 0, b.bpp - 1 do
                local v = math.floor(base + edge + k * 25 + rnd(13))
                b.data[y * b.stride + x * b.bpp + k] = v < 0 and 0 or (v > 255 and 255 or v)
            end
        end
    end
    return b
end
local function clone(b) local c = BB.new(b.w, b.h, b.t); ffi.copy(c.data, b.data, b.stride * b.h); return c end
local function restore(d, s) ffi.copy(d.data, s.data, s.stride * s.h) end
local function bytes(b) return ffi.string(b.data, b.stride * b.h) end

local half, ghalf, full, gfull = {}, {}, {}, {}
for i = 1, 3 do
    half[i], ghalf[i] = frame(536, 302, BB.TYPE_BBRGB32, i), frame(536, 302, BB.TYPE_BB8, i)
    full[i], gfull[i] = frame(1072, 604, BB.TYPE_BBRGB32, i), frame(1072, 604, BB.TYPE_BB8, i)
end

local REPS = tonumber(os.getenv("REPS") or 5)
local diffs = 0
local function median(t) table.sort(t); return t[math.ceil(#t / 2)] end
-- mk(E) -> fn(i) [, prep(i), out() -> bytes]
local function stage(name, n, mk)
    local list = OLD and { NEW, OLD } or { NEW }
    local runs, outs = {}, {}
    for k, E in ipairs(list) do
        local fn, prep, out = mk(E)
        runs[k] = { fn = fn, prep = prep, out = out, t = {} }
    end
    for _, r in ipairs(runs) do for i = 1, 2 do if r.prep then r.prep(i) end; r.fn(i) end end -- warm up
    for rep = 1, REPS do
        for i = 1, n do
            for j = 1, #runs do
                local r = runs[(j + rep + i) % #runs + 1]
                if r.prep then r.prep(i) end
                local t0 = realclock(); r.fn(i); r.t[#r.t + 1] = (realclock() - t0) * 1000
            end
        end
    end
    for k, r in ipairs(runs) do if r.out then if r.prep then r.prep(1) end; r.fn(1); outs[k] = r.out() end end
    local line = string.format("%-30s new %7.3f ms", name, median(runs[1].t))
    if OLD then
        local o = median(runs[2].t)
        local same = outs[1] == outs[2]
        if not same then diffs = diffs + 1 end
        line = line .. string.format("   old %7.3f ms  %5.2fx  %s", o, o / median(runs[1].t), same and "identical" or "OUTPUT DIFFERS")
    end
    print(line)
end

local sat, A, D = NEW.parseCSS("brightness(1.15) saturate(1.4) contrast(1.08)")
local spec = { gains = { 1.04, 1.0, 0.96 }, ex = 1 / 1.1, sat = sat, A = A, D = D }
for _, st in ipairs({
    { "applyFX colour 536x302", half, function(E) local fx = E.makeFX(spec); return function(b) E.applyFX(b, fx, true) end end },
    { "applyFX grey 536x302", ghalf, function(E) local fx = E.makeFX(spec); return function(b) E.applyFX(b, fx, true) end end },
    { "sharpen colour 536x302", half, function(E) local sh = E.makeSharpen(E.SHARPEN.medium); return function(b) E.sharpen(b, sh, true) end end },
    { "sharpen grey 536x302", ghalf, function(E) local sh = E.makeSharpen(E.SHARPEN.medium); return function(b) E.sharpen(b, sh, true) end end },
}) do
    stage(st[1], 10, function(E)
        local w = clone(st[2][1])
        local f = st[3](E)
        return function() f(w) end, function(i) restore(w, st[2][(i - 1) % 3 + 1]) end, function() return bytes(w) end
    end)
end
for _, u in ipairs({ { "upscale 2x colour", half }, { "upscale 2x grey", ghalf } }) do
    stage(u[1], 10, function(E)
        local pool, last = E.newDecoder(), nil
        return function(i) last = E.upscale(u[2][(i - 1) % 3 + 1], 1072, 604, pool, last) end, nil, function() return bytes(last) end
    end)
end
for _, key in ipairs({ "hybrid", "hybridturbo", "flow", "flowcolor", "color" }) do
    stage("present " .. key .. " 1072x604", 12, function(E)
        local eng, mode, fi, clock = E.new(), E.BY_KEY[key], 0, 0
        local frames = mode.grey and gfull or full
        local log = {}
        local function rec(_, x, y, w, h) log[#log + 1] = x .. "," .. y .. "," .. w .. "," .. h end
        return function()
            Screen.refreshA2, Screen.refreshFast, Screen.refreshFull, Screen.refreshPartial = rec, rec, rec, rec
            fi = fi + 1; clock = clock + 0.05; fake = clock
            eng:present(frames[(fi - 1) % 3 + 1], frames[(fi - 2) % 3 + 1], 0, 200, 0, 200, 1072, 604, mode, { hq = fi == 1 })
            fake = nil
        end, nil, function() return table.concat(log, ";") end
    end)
end
if OLD then print(diffs == 0 and "all outputs identical" or (diffs .. " stage(s) with different output")) end
