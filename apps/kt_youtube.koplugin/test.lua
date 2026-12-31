-- kt_youtube: the per-frame e-ink pipeline (ktyt_eink.lua) against straightforward reference versions of the
-- same maths (the pre-optimisation code, kept here): colour FX, sharpening, upscaling, tile / block
-- difference, rectangle merging, layout, and present() end to end. Plain LuaJIT FFI buffers stand in for
-- KOReader's blitbuffers, so no KOReader library is needed. Run from the repo root:
--   luajit apps/kt_youtube.koplugin/test.lua
local ffi = require("ffi")
local bit = require("bit")

---------------------------------------------------------------------------------------------------
-- stand-ins for ffi/blitbuffer, device, logger, ffi/util
---------------------------------------------------------------------------------------------------
local BB = { TYPE_BB8 = 1, TYPE_BBRGB24 = 4, TYPE_BBRGB32 = 5 }
local M = {}
M.__index = M
function BB.new(w, h, t)
    t = t or BB.TYPE_BB8
    local bpp = t == BB.TYPE_BBRGB32 and 4 or (t == BB.TYPE_BBRGB24 and 3 or 1)
    local pad = (w % 3) * bpp -- a stride wider than the row, like real buffers can have
    return setmetatable({ w = w, h = h, t = t, bpp = bpp, stride = w * bpp + pad,
        data = ffi.new("uint8_t[?]", (w * bpp + pad) * h) }, M)
end
function M:getWidth() return self.w end
function M:getHeight() return self.h end
function M:getType() return self.t end
function M:free() end
function M:blitFrom(src, dx, dy, sx, sy, w, h)
    sx, sy, dx, dy = sx or 0, sy or 0, dx or 0, dy or 0
    w, h = w or src.w, h or src.h
    if sx < 0 then dx, w, sx = dx - sx, w + sx, 0 end
    if sy < 0 then dy, h, sy = dy - sy, h + sy, 0 end
    if dx < 0 then sx, w, dx = sx - dx, w + dx, 0 end
    if dy < 0 then sy, h, dy = sy - dy, h + dy, 0 end
    w = math.min(w, src.w - sx, self.w - dx); h = math.min(h, src.h - sy, self.h - dy)
    if w <= 0 or h <= 0 then return end
    local bpp = self.bpp
    for j = 0, h - 1 do
        local d, s = self.data + (dy + j) * self.stride + dx * bpp, src.data + (sy + j) * src.stride + sx * src.bpp
        if src.bpp == bpp then ffi.copy(d, s, w * bpp)
        else for i = 0, w - 1 do for k = 0, bpp - 1 do d[i * bpp + k] = s[i * src.bpp] end end end
    end
end
local clock = 0
local updates = {}
local Screen = { bb = BB.new(200, 160, BB.TYPE_BBRGB32) }
function Screen:isBGRFrameBuffer() return true end
function Screen:isColorEnabled() return true end
for _, k in ipairs({ "refreshA2", "refreshFast", "refreshFull", "refreshPartial" }) do
    Screen[k] = function(_, x, y, w, h) updates[#updates + 1] = { k, x, y, w, h } end
end
local saved = {}
for _, k in ipairs({ "ffi/blitbuffer", "device", "logger", "ffi/util" }) do saved[k] = package.loaded[k] end
package.loaded["ffi/blitbuffer"] = BB
package.loaded["device"] = { screen = Screen }
package.loaded["logger"] = { warn = function() end, info = function() end, dbg = function() end }
package.loaded["ffi/util"] = { getTimestamp = function() return clock end }
-- ktyt_eink.lua next to this file (run from the repo root, the plugin folder or anywhere by path)
local function here()
    local d = (arg and arg[0] or ""):match("^(.*/)")
    if d then return d end
    local f = io.open("ktyt_eink.lua")
    if f then f:close(); return "" end
    return "apps/kt_youtube.koplugin/"
end
local E = dofile(here() .. "ktyt_eink.lua")
for k, v in pairs(saved) do package.loaded[k] = v end
local T = E._t

local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local seed = 20261231
local function rnd(k) seed = (seed * 1103515245 + 12345) % 2147483648; return math.floor(seed / 65536) % k end
-- a frame with smooth areas, edges and noise (so thresholds and clamps are all exercised)
local function frame(w, h, t, salt)
    local b = BB.new(w, h, t)
    local p = ffi.cast("uint8_t*", b.data)
    for y = 0, h - 1 do
        for x = 0, w * b.bpp - 1 do
            local v = ((x * 7 + y * 3 + salt * 11) % 256 + (x % 23 < 4 and 120 or 0) + rnd(9)) % 256
            if rnd(50) == 0 then v = rnd(2) * 255 end
            p[y * b.stride + x] = v
        end
    end
    return b
end
local function copy(b) local c = BB.new(b.w, b.h, b.t); ffi.copy(c.data, b.data, b.stride * b.h); return c end
local function rowsEqual(a, b)
    if a.w ~= b.w or a.h ~= b.h or a.bpp ~= b.bpp then return false end
    for y = 0, a.h - 1 do
        if ffi.string(a.data + y * a.stride, a.w * a.bpp) ~= ffi.string(b.data + y * b.stride, b.w * b.bpp) then return false end
    end
    return true
end

---------------------------------------------------------------------------------------------------
-- reference versions (the straightforward per-pixel code)
---------------------------------------------------------------------------------------------------
local R = {}
function R.applyFX(bb, fx, bgr)
    local w, h, stride = bb.w, bb.h, bb.stride
    local p = ffi.cast("uint8_t*", bb.data)
    if bb.t ~= BB.TYPE_BBRGB32 then
        for y = 0, h - 1 do for x = 0, w - 1 do p[y * stride + x] = fx.Y[p[y * stride + x]] end end
        return
    end
    local ri, bi = bgr and 2 or 0, bgr and 0 or 2
    for y = 0, h - 1 do
        local row = p + y * stride
        for o = 0, (w - 1) * 4, 4 do
            if fx.direct then
                row[o + ri] = fx.direct[1][row[o + ri]]; row[o + 1] = fx.direct[2][row[o + 1]]; row[o + bi] = fx.direct[3][row[o + bi]]
            else
                local r, g, b = fx.l1[1][row[o + ri]], fx.l1[2][row[o + 1]], fx.l1[3][row[o + bi]]
                local l = fx.SL[bit.rshift(54 * r + 183 * g + 19 * b, 8)]
                row[o + ri] = fx.F[fx.SC[r] + l]; row[o + 1] = fx.F[fx.SC[g] + l]; row[o + bi] = fx.F[fx.SC[b] + l]
            end
        end
    end
end
function R.sharpen(bb, sh, bgr)
    local w, h, stride = bb.w, bb.h, bb.stride
    if w < 3 or h < 3 then return end
    local p = ffi.cast("uint8_t*", bb.data)
    local L = ffi.new("uint8_t[?]", w * h)
    local color = bb.t == BB.TYPE_BBRGB32
    local ri, bi = bgr and 2 or 0, bgr and 0 or 2
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local o = y * stride + (color and x * 4 or x)
            L[y * w + x] = color and bit.rshift(54 * p[o + ri] + 183 * p[o + 1] + 19 * p[o + bi], 8) or p[o]
        end
    end
    for y = 1, h - 2 do
        local up, mid, dn = L + (y - 1) * w, L + y * w, L + (y + 1) * w
        for x = 1, w - 2 do
            local c = mid[x]
            local blur = bit.rshift(4 * c + 2 * (mid[x - 1] + mid[x + 1] + up[x] + dn[x]) + up[x - 1] + up[x + 1] + dn[x - 1] + dn[x + 1] + 8, 4)
            local d = sh.DT[c - blur + 255]
            if d ~= 0 then
                local o = y * stride + (color and x * 4 or x)
                for k = 0, color and 2 or 0 do p[o + k] = sh.CL[p[o + k] + d + 96] end
            end
        end
    end
end
function R.upscale(src, dw, dh)
    local dst = BB.new(dw, dh, src.t)
    for y = 0, dh - 1 do
        local sy = math.min(src.h - 1, math.floor(y * src.h / dh))
        for x = 0, dw - 1 do
            local sx = math.min(src.w - 1, math.floor(x * src.w / dw))
            for k = 0, src.bpp - 1 do dst.data[y * dst.stride + x * dst.bpp + k] = src.data[sy * src.stride + sx * src.bpp + k] end
        end
    end
    return dst
end
function R.tileDiff(a, b, ox, oy, rx, ry, rw, rh)
    local bpp = a.bpp
    local function luma(p, off) if bpp == 1 then return p[off] end return (p[off] * 3 + p[off + 1] * 6 + p[off + 2]) / 10 end
    local x0, y0 = math.max(0, rx - ox), math.max(0, ry - oy)
    local x1, y1 = math.min(a.w, rx - ox + rw) - 1, math.min(a.h, ry - oy + rh) - 1
    if x1 < x0 or y1 < y0 then return 0, 0 end
    local sum, cnt, big = 0, 0, 0
    for yy = y0 + 3, y1, 8 do
        for xx = x0 + 3, x1, 8 do
            local d = luma(a.data, yy * a.stride + xx * bpp) - luma(b.data, yy * b.stride + xx * bpp)
            if d < 0 then d = -d end
            sum = sum + d; cnt = cnt + 1
            if d > 64 then big = big + 1 end
        end
    end
    if cnt == 0 then return 0, 0 end
    return sum / cnt, big / cnt
end
function R.mergeRects(g, want, canBridge)
    local nc, nr = g.nc, g.nr
    local open, out = {}, {}
    for r = 0, nr - 1 do
        local runs = {}
        local c = 0
        while c < nc do
            if want[r * nc + c + 1] then
                local c0 = c
                while c + 1 < nc and (want[r * nc + c + 2] or (canBridge and c + 2 < nc and canBridge(r * nc + c + 2) and want[r * nc + c + 3])) do c = c + 1 end
                runs[#runs + 1] = { c0, c }
            end
            c = c + 1
        end
        local nopen = {}
        for _, run in ipairs(runs) do
            local k = run[1] .. ":" .. run[2]
            local rect = open[k]
            if rect then rect.r1 = r; open[k] = nil else rect = { c0 = run[1], c1 = run[2], r0 = r, r1 = r }; out[#out + 1] = rect end
            nopen[k] = rect
        end
        open = nopen
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- colour FX
---------------------------------------------------------------------------------------------------
do
    local sat, A, D, rest = E.parseCSS("brightness(1.15) saturate(1.4) contrast(1.08) hue-rotate(10deg)")
    check(math.abs(sat - 1.4) < 1e-9 and math.abs(A - 1.15 * 1.08) < 1e-9 and math.abs(D - (-0.5 * 1.08 + 0.5)) < 1e-9, "parseCSS folds brightness/contrast/saturate")
    check(rest == "hue-rotate(10deg)", "parseCSS keeps what it can't fold")
    local s2 = E.parseCSS("grayscale(1) contrast(110%)")
    check(s2 == 0, "parseCSS grayscale(1) = saturation 0")
    local specs = {
        { gains = { 1.04, 1.0, 0.96 }, ex = 1 / 1.1, sat = sat, A = A, D = D },
        { gains = { 1.04, 1.0, 0.96 }, ex = 1 / 1.1, sat = 1, A = A, D = D }, -- direct path
        { gains = { 0.9, 1.1, 1.0 }, ex = 1.2, sat = 0, A = 1.3, D = -0.1 },   -- grayscale, clipping
        { gains = { 1, 1, 1 }, ex = 1, sat = 2.5, A = 0.8, D = 0.15 },          -- out-of-range saturation
    }
    for si, spec in ipairs(specs) do
        local fx = E.makeFX(spec)
        for _, t in ipairs({ BB.TYPE_BBRGB32, BB.TYPE_BB8 }) do
            for _, bgr in ipairs({ true, false }) do
                local a = frame(97, 31, t, si)
                local b = copy(a)
                E.applyFX(a, fx, bgr); R.applyFX(b, fx, bgr)
                check(rowsEqual(a, b), "applyFX = reference, spec " .. si .. ", type " .. t .. (bgr and " BGR" or " RGB"))
            end
        end
    end
    -- the 4th byte of a 32-bit pixel is left alone
    local fx = E.makeFX(specs[1])
    local a = frame(16, 4, BB.TYPE_BBRGB32, 9)
    local before = {}
    for i = 0, 15 do before[i] = a.data[i * 4 + 3] end
    E.applyFX(a, fx, true)
    local kept = true
    for i = 0, 15 do kept = kept and a.data[i * 4 + 3] == before[i] end
    check(kept, "applyFX keeps the X byte")
end

---------------------------------------------------------------------------------------------------
-- sharpening
---------------------------------------------------------------------------------------------------
for _, lv in ipairs({ "light", "medium", "strong" }) do
    local sh = E.makeSharpen(E.SHARPEN[lv])
    for _, t in ipairs({ BB.TYPE_BBRGB32, BB.TYPE_BB8 }) do
        for _, size in ipairs({ { 83, 29 }, { 3, 3 }, { 4, 7 }, { 2, 9 } }) do
            for _, bgr in ipairs({ true, false }) do
                local a = frame(size[1], size[2], t, #lv + size[1])
                local b = copy(a)
                E.sharpen(a, sh, bgr); R.sharpen(b, sh, bgr)
                check(rowsEqual(a, b), string.format("sharpen = reference, %s %dx%d type %d %s", lv, size[1], size[2], t, bgr and "BGR" or "RGB"))
            end
        end
    end
end
check(E.makeSharpen(0) == nil and E.makeSharpen(nil) == nil, "sharpen off = no sharpener")
do -- a sharpener reused on a wider frame grows its row buffer
    local sh = E.makeSharpen(1.1)
    for _, w in ipairs({ 20, 60, 30 }) do
        local a = frame(w, 12, BB.TYPE_BBRGB32, w); local b = copy(a)
        E.sharpen(a, sh, true); R.sharpen(b, sh, true)
        check(rowsEqual(a, b), "sharpen reuse at width " .. w)
    end
end

---------------------------------------------------------------------------------------------------
-- upscaling
---------------------------------------------------------------------------------------------------
do
    local pool = E.newDecoder()
    for _, t in ipairs({ BB.TYPE_BBRGB32, BB.TYPE_BB8 }) do
        for _, s in ipairs({ { 40, 23, 80, 46 }, { 40, 23, 61, 35 }, { 40, 23, 80, 47 }, { 17, 9, 17, 9 } }) do
            local src = frame(s[1], s[2], t, s[3])
            local out = E.upscale(src, s[3], s[4], pool, nil)
            check(rowsEqual(out, R.upscale(src, s[3], s[4])), string.format("upscale %dx%d -> %dx%d type %d", s[1], s[2], s[3], s[4], t))
        end
    end
end

---------------------------------------------------------------------------------------------------
-- tile and block differences
---------------------------------------------------------------------------------------------------
do
    for _, t in ipairs({ BB.TYPE_BBRGB32, BB.TYPE_BB8 }) do
        local a, b = frame(150, 90, t, 1), frame(150, 90, t, 1)
        -- b: a with a moving square and some noise, so means and "big" shares vary per tile
        for y = 20, 50 do for x = 30 * b.bpp, 70 * b.bpp do b.data[y * b.stride + x] = 255 - b.data[y * b.stride + x] end end
        local same, cases = true, 0
        for _, r in ipairs({ { 0, 0, 0, 0, 150, 90 }, { 0, 0, 16, 32, 48, 32 }, { 10, 5, 0, 0, 64, 64 }, { 10, 5, 140, 80, 64, 64 },
            { 0, 0, 200, 0, 30, 30 }, { -8, -3, 0, 0, 40, 40 }, { 0, 0, 3, 3, 5, 5 } }) do
            local m1, b1 = T.tileDiff(a, b, r[1], r[2], r[3], r[4], r[5], r[6])
            local m2, b2 = R.tileDiff(a, b, r[1], r[2], r[3], r[4], r[5], r[6])
            same = same and m1 == m2 and b1 == b2
            cases = cases + 1
        end
        check(same, "tileDiff = reference to the last bit (" .. cases .. " rectangles), type " .. t)
        local m, big = T.tileDiff(a, copy(a), 0, 0, 0, 0, 150, 90)
        check(m == 0 and big == 0, "tileDiff of identical frames is 0")
        check(T.tileDiff(a, nil, 0, 0, 0, 0, 10, 10) == 255, "tileDiff without a reference = everything changed")
        check(T.tileDiff(a, BB.new(149, 90, t), 0, 0, 0, 0, 10, 10) == 255, "tileDiff of different sizes = everything changed")
        -- flow: blockDiffAll for every block = blockDiff per block, for several grid placements
        for _, pl in ipairs({ { 0, 0, 0, 0, 150, 90, 32 }, { 0, 0, 5, 7, 150, 90, 32 }, { -16, -16, 0, 0, 150, 90, 16 }, { 0, 0, 0, 0, 120, 60, 24 } }) do
            local ox, oy, gx, gy, gw, gh, B = pl[1], pl[2], pl[3], pl[4], pl[5], pl[6], pl[7]
            local g = { x = gx, y = gy, w = gw, h = gh, B = B, nc = math.ceil(gw / B), nr = math.ceil(gh / B) }
            for pass = 1, 2 do -- the second pass reuses the cached sample plan
                T.blockDiffAll(a, b, a.bpp, g, ox, oy)
                local ok, blocks = true, 0
                for r = 0, g.nr - 1 do
                    local by = g.y + r * B - oy
                    local y0, y1 = math.max(0, by), math.min(a.h, by + B) - 1
                    for c = 0, g.nc - 1 do
                        local i = r * g.nc + c + 1
                        local bx = g.x + c * B - ox
                        local x0, x1 = math.max(0, bx), math.min(a.w, bx + B) - 1
                        local has = x1 >= x0 and y1 >= y0
                        if has ~= (g.dhas[i] and true or false) then ok = false end
                        if has then
                            local mx, mean = T.blockDiff(a, b, a.bpp, x0, y0, x1, y1)
                            if mx ~= g.dmx[i] or mean ~= g.dmean[i] then ok = false end
                            blocks = blocks + 1
                        end
                    end
                end
                check(ok and blocks > 0, string.format("blockDiffAll = blockDiff, type %d, grid at %d,%d B=%d pass %d (%d blocks)", t, gx - ox, gy - oy, B, pass, blocks))
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- rectangle merging
---------------------------------------------------------------------------------------------------
do
    local ok_ref, ok_cover = true, true
    for trial = 1, 300 do
        local g = { nc = 1 + rnd(12), nr = 1 + rnd(9) }
        local want, idle = {}, {}
        for i = 1, g.nc * g.nr do
            want[i] = rnd(3) == 0 or (trial % 7 == 0)
            if rnd(4) == 0 then want[i] = false end
            idle[i] = rnd(2) == 0
        end
        local bridge = trial % 2 == 0 and function(i) return idle[i] end or nil
        local a, b = T.mergeRects(g, want, bridge), R.mergeRects(g, want, bridge)
        if #a ~= #b then ok_ref = false end
        for k = 1, math.min(#a, #b) do
            if a[k].c0 ~= b[k].c0 or a[k].c1 ~= b[k].c1 or a[k].r0 ~= b[k].r0 or a[k].r1 ~= b[k].r1 then ok_ref = false end
        end
        -- every wanted block in exactly one rectangle; extra blocks only idle bridges
        local seen = {}
        for _, rc in ipairs(a) do
            for r = rc.r0, rc.r1 do for c = rc.c0, rc.c1 do
                local i = r * g.nc + c + 1
                if seen[i] then ok_cover = false end
                seen[i] = true
                if not want[i] and not (bridge and idle[i]) then ok_cover = false end
            end end
        end
        for i = 1, g.nc * g.nr do if want[i] and not seen[i] then ok_cover = false end end
    end
    check(ok_ref, "mergeRects = reference on 300 random grids")
    check(ok_cover, "mergeRects covers every wanted block once, bridges only idle blocks")
end

---------------------------------------------------------------------------------------------------
-- layout: 16-px aligned edges, regions tile the rectangle without overlap
---------------------------------------------------------------------------------------------------
do
    local e = T.edges(100, 604, 4)
    local ok = e[1] == 100 and e[#e] == 704 and #e == 5
    for i = 2, #e - 1 do ok = ok and (e[i] - 100) % 16 == 0 and e[i] > e[i - 1] end
    check(ok, "edges: 16-px aligned, increasing, end at the edge")
    local tiny = T.edges(0, 20, 6)
    local inc = true
    for i = 2, #tiny do inc = inc and tiny[i] > tiny[i - 1] end
    check(inc, "edges never repeat on a tiny rectangle")
    for _, key in ipairs({ "hybrid", "hybridturbo", "colorstream", "color", "flow" }) do
        local eng = E.new()
        local mode = E.BY_KEY[key]
        eng:layout(8, 40, 1072 - 16, 604, mode)
        local area, overlap = 0, false
        for i, r in ipairs(eng.regions) do
            area = area + r.w * r.h
            for j = i + 1, #eng.regions do
                local s = eng.regions[j]
                if r.x < s.x + s.w and s.x < r.x + r.w and r.y < s.y + s.h and s.y < r.y + r.h then overlap = true end
            end
        end
        if mode.strat == "flow" then
            check(eng.grid and eng.grid.nc == math.ceil(1056 / 32) and eng.grid.nr == math.ceil(604 / 32), "flow layout: block grid")
        else
            check(area == 1056 * 604 and not overlap, key .. " layout: regions cover the rectangle once")
        end
    end
end

---------------------------------------------------------------------------------------------------
-- present() end to end (stub screen, fake clock)
---------------------------------------------------------------------------------------------------
do
    local function run(key, frames, steps)
        local eng = E.new()
        local mode = E.BY_KEY[key]
        Screen.bb = BB.new(200, 160, BB.TYPE_BBRGB32)
        local per = {}
        for i = 1, steps do
            clock = clock + 0.05
            updates = {}
            eng:present(frames[(i - 1) % #frames + 1], frames[(i - 2) % #frames + 1], 4, 10, 4, 10, 192, 128, mode, { hq = i == 1 })
            per[i] = updates
        end
        return per, eng
    end
    local a = frame(192, 128, BB.TYPE_BBRGB32, 3)
    -- a still picture: after the first full frame, Flow sends nothing until the settle redraw, then nothing
    local per = run("flow", { a }, 30)
    check(#per[1] == 1, "flow: first frame = one full update")
    local quiet = true
    for i = 2, 10 do if #per[i] > 0 then quiet = false end end
    check(quiet, "flow: a still picture sends no updates")
    -- a small change: only the blocks under it are sent
    local b = copy(a)
    for y = 40, 50 do for x = 70 * 4, 80 * 4 - 1 do b.data[y * b.stride + x] = 255 - b.data[y * b.stride + x] end end
    -- (after the first full update has finished: blocks still in flight are held back, not sent)
    local seq = {}
    for i = 1, 14 do seq[i] = i <= 12 and a or b end
    local per2 = run("flow", seq, 13)
    local u = per2[13]
    local inside = #u > 0
    for _, q in ipairs(u) do
        -- the change is at (74..84, 50..60) on screen; blocks are 32 px from (4, 10)
        inside = inside and q[2] <= 74 and q[2] + q[4] >= 84 and q[3] <= 50 and q[3] + q[5] >= 61 and q[4] <= 64 and q[5] <= 64
    end
    if not inside then for _, q in ipairs(u) do print("  sent", q[1], q[2], q[3], q[4], q[5]) end end
    check(inside, "flow: a small change sends only the blocks under it")
    -- the framebuffer shows the frame after a full update
    local _, eng = run("color", { a }, 2)
    local fb, ok = Screen.bb, true
    for y = 0, 127, 17 do
        ok = ok and ffi.string(fb.data + (y + 10) * fb.stride + 4 * 4, 192 * 4) == ffi.string(a.data + y * a.stride, 192 * 4)
    end
    check(ok and eng.frames == 2, "whole: the frame is in the framebuffer")
    -- hybrid: unchanged tiles are not resent
    local per3 = run("hybrid", { a }, 4)
    check(#per3[1] == 1 and #per3[3] == 0, "hybrid: still picture, no tile updates after the first frame")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
