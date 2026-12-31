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
local function median(t) table.sort(t); return t[math.ceil(#t / 2)] end
local OLD = arg[1] and arg[1] ~= "--clip" and arg[1] ~= "--flow" and dofile(arg[1])

---------------------------------------------------------------------------------------------------
-- --clip FILE.raw [W H]: panel simulation on real decoded frames (bgr0 at capture size, default 536x302,
-- e.g. ffmpeg -i clip -vf "select=not(mod(n\,4)),scale=536:302" -vsync 0 -pix_fmt bgr0 -f rawvideo F.raw).
-- Each frame is upscaled 2x (as the Chromium engine does) and presented in a mode at 7.5 fps. Every fast
-- rectangle the engine sends is dithered three ways, each against its own model of the panel: per-channel
-- Floyd-Steinberg inside the rectangle (stand-in for hwtcon's "S", today's colour default), the blue-noise
-- and the Bayer threshold of E.ditherRect (what E.sw_dither sends). Reported: channel-pixels flipped per
-- displayed frame, and 32-px blocks really driven (> 2 % of their pixels flipped) per frame; plus the
-- engine's own rectangles per frame, with and without E.flow_bbox and E.a2_prep.
---------------------------------------------------------------------------------------------------
if arg[1] == "--clip" then
    local E = NEW
    local path, cw, ch = arg[2], tonumber(arg[3] or 536), tonumber(arg[4] or 302)
    local f = assert(io.open(path, "rb"))
    local raw = f:read("*a"); f:close()
    local fsz = cw * ch * 4
    local nf = math.floor(#raw / fsz)
    local VX, VY, VW, VH = 0, 200, cw * 2, ch * 2
    local caps = {}
    for i = 1, nf do
        local b = BB.new(cw, ch, BB.TYPE_BBRGB32)
        ffi.copy(b.data, raw:sub((i - 1) * fsz + 1, i * fsz), fsz)
        caps[i] = b
    end
    raw = nil
    local fb = Screen.bb
    local NBX, NBY = math.ceil(VW / 32), math.ceil(VH / 32)
    local function newState() local s = ffi.new("uint8_t[?]", VW * VH * 3); ffi.fill(s, VW * VH * 3, 2); return s end
    local tmp = ffi.new("uint8_t[?]", VW * VH * 4)
    local e0, e1 = ffi.new("int32_t[?]", (VW + 2) * 3), ffi.new("int32_t[?]", (VW + 2) * 3)
    local function fsDither(buf, w, h) -- per-channel Floyd-Steinberg, threshold 128, in place (stride w*4)
        ffi.fill(e0, (VW + 2) * 12); ffi.fill(e1, (VW + 2) * 12)
        local cur, nxt = e0, e1
        for y = 0, h - 1 do
            local row = buf + y * w * 4
            for x = 0, w - 1 do
                for k = 0, 2 do
                    local v = row[x * 4 + k] + math.floor(cur[(x + 1) * 3 + k] / 16)
                    local o = v >= 128 and 255 or 0
                    row[x * 4 + k] = o
                    local e = v - o
                    cur[(x + 2) * 3 + k] = cur[(x + 2) * 3 + k] + 7 * e
                    nxt[x * 3 + k] = nxt[x * 3 + k] + 3 * e
                    nxt[(x + 1) * 3 + k] = nxt[(x + 1) * 3 + k] + 5 * e
                    nxt[(x + 2) * 3 + k] = nxt[(x + 2) * 3 + k] + e
                end
            end
            cur, nxt = nxt, cur
            ffi.fill(nxt, (VW + 2) * 12)
        end
    end
    local function run(key, opts)
        opts = opts or {}
        E.flow_bbox, E.a2_prep = opts.bbox or 0, opts.prep or false
        local methods = opts.methods or {}
        local st, flips, blocks = {}, {}, {}
        for m = 1, #methods do st[m], flips[m], blocks[m] = newState(), 0, 0 end
        local bflip = ffi.new("int32_t[?]", NBX * NBY)
        local nrect, maxrect, frames_n, area, du_n, a2_n = 0, 0, 0, 0, 0, 0
        local settle_px = 0
        local per = 0
        local function hook(kind)
            return function(_, x, y, w, h)
                per = per + 1
                if kind == "A2" then a2_n = a2_n + 1 elseif kind == "DU" then du_n = du_n + 1
                elseif kind == "settle" then settle_px = settle_px + w * h end
                local x0, y0 = x - VX, y - VY
                w, h = math.min(w, VW - x0), math.min(h, VH - y0)
                if x0 < 0 or y0 < 0 or w <= 0 or h <= 0 then return end
                for m, meth in ipairs(methods) do
                    local s = st[m]
                    if kind == "settle" then
                        for j = 0, h - 1 do ffi.fill(s + ((y0 + j) * VW + x0) * 3, w * 3, 2) end
                    else
                        for j = 0, h - 1 do ffi.copy(tmp + j * w * 4, fb.data + (y + j) * fb.stride + x * 4, w * 4) end
                        if meth == "fs" then fsDither(tmp, w, h)
                        else E.ditherRect(tmp, w * 4, 0, 0, w, h, meth, "threshold", 1, false, 16, 0, x, y) end
                        local fl = 0
                        for j = 0, h - 1 do
                            local srow = s + ((y0 + j) * VW + x0) * 3
                            local trow = tmp + j * w * 4
                            local by = math.floor((y0 + j) / 32) * NBX
                            for i = 0, w - 1 do
                                local bx = by + math.floor((x0 + i) / 32)
                                for k = 0, 2 do
                                    local nb = trow[i * 4 + k] == 255 and 1 or 0
                                    if srow[i * 3 + k] ~= nb then srow[i * 3 + k] = nb; fl = fl + 1; bflip[bx] = bflip[bx] + 1 end
                                end
                            end
                        end
                        flips[m] = flips[m] + fl
                    end
                end
            end
        end
        Screen.refreshA2, Screen.refreshFast = hook("A2"), hook("DU")
        Screen.refreshPartial, Screen.refreshFull = hook("settle"), hook("settle")
        local eng, mode = E.new(), E.BY_KEY[key]
        local pool, last = E.newDecoder(), nil
        local prev
        local clock = 10
        for i = 1, nf do
            clock = clock + 4 / 30; fake = clock
            local img = E.upscale(caps[i], VW, VH, pool, last); last = img
            per = 0
            eng:present(img, prev, VX, VY, VX, VY, VW, VH, mode, { hq = i == 1 })
            fake = nil
            prev = img
            if i > 1 then
                frames_n = frames_n + 1
                nrect = nrect + per; maxrect = math.max(maxrect, per)
                area = area + (eng.changed or 0)
            end
        end
        return { frames = frames_n, rects = nrect / math.max(1, frames_n), maxrect = maxrect, area = area / math.max(1, frames_n),
            du = du_n, a2 = a2_n, flips = flips, nf = frames_n, settle = settle_px / (VW * VH) / math.max(1, frames_n) }
    end
    -- block counts per method: one run per method (the engine is deterministic: same rectangles each time)
    local function blocksFor(key, meth, opts)
        opts = opts or {}
        local tot = 0
        local st = newState()
        local bflip = ffi.new("int32_t[?]", NBX * NBY)
        local hookf = function(kind) return function(_, x, y, w, h)
            local x0, y0 = x - VX, y - VY
            w, h = math.min(w, VW - x0), math.min(h, VH - y0)
            if x0 < 0 or y0 < 0 or w <= 0 or h <= 0 then return end
            if kind == "settle" then for j = 0, h - 1 do ffi.fill(st + ((y0 + j) * VW + x0) * 3, w * 3, 2) end return end
            for j = 0, h - 1 do ffi.copy(tmp + j * w * 4, fb.data + (y + j) * fb.stride + x * 4, w * 4) end
            if meth == "fs" then fsDither(tmp, w, h) else E.ditherRect(tmp, w * 4, 0, 0, w, h, meth, "threshold", 1, false, 16, 0, x, y) end
            for j = 0, h - 1 do
                local srow, trow = st + ((y0 + j) * VW + x0) * 3, tmp + j * w * 4
                local by = math.floor((y0 + j) / 32) * NBX
                for i = 0, w - 1 do
                    local bx = by + math.floor((x0 + i) / 32)
                    for k = 0, 2 do
                        local nb = trow[i * 4 + k] == 255 and 1 or 0
                        if srow[i * 3 + k] ~= nb then srow[i * 3 + k] = nb; bflip[bx] = bflip[bx] + 1 end
                    end
                end
            end
        end end
        Screen.refreshA2, Screen.refreshFast, Screen.refreshPartial, Screen.refreshFull = hookf("f"), hookf("f"), hookf("settle"), hookf("settle")
        E.flow_bbox, E.a2_prep = opts.bbox or 0, opts.prep or false
        local eng, mode = E.new(), E.BY_KEY[key]
        local pool, last, prev = E.newDecoder(), nil, nil
        local clock = 10
        local frames_n = 0
        for i = 1, nf do
            clock = clock + 4 / 30; fake = clock
            local img = E.upscale(caps[i], VW, VH, pool, last); last = img
            ffi.fill(bflip, NBX * NBY * 4)
            eng:present(img, prev, VX, VY, VX, VY, VW, VH, mode, { hq = i == 1 })
            fake = nil; prev = img
            if i > 1 then
                frames_n = frames_n + 1
                local nbk = 0
                for b = 0, NBX * NBY - 1 do
                    local bw = math.min(32, VW - (b % NBX) * 32) * math.min(32, VH - math.floor(b / NBX) * 32) * 3
                    if bflip[b] > 0.02 * bw then nbk = nbk + 1 end
                end
                tot = tot + nbk / (NBX * NBY)
            end
        end
        return tot / math.max(1, frames_n)
    end
    local name = path:match("([^/]+)$")
    print(string.format("clip %s: %d frames %dx%d -> %dx%d, 7.5 fps", name, nf, cw, ch, VW, VH))
    local meths = { "fs", "bluenoise", "bayer" }
    for _, key in ipairs({ "fastcolor", "flowcolor" }) do
        local r = run(key, { methods = meths })
        local px = VW * VH * 3 * r.nf
        local line = string.format("  %-10s rects/frame %.2f (max %d), area sent %.0f%%", key, r.rects, r.maxrect, r.area * 100)
        for m, meth in ipairs(meths) do
            line = line .. string.format(" | %s flips %.1f%% blocks %.1f%%", meth, r.flips[m] / px * 100, blocksFor(key, meth) * 100)
        end
        print(line)
    end
    for _, key in ipairs({ "flow", "flowcolor" }) do
        for _, o in ipairs({ { bbox = 0 }, { bbox = 0.85 }, { prep = true }, { prep = true, bbox = 0.85 } }) do
            local r = run(key, o)
            print(string.format("  %-10s bbox %.2f prep %-5s: rects/frame %.2f (max %d), area sent %.0f%%, A2 %d DU %d, colour settle %.0f%%/frame", key, o.bbox or 0,
                tostring(o.prep or false), r.rects, r.maxrect, r.area * 100, r.a2, r.du, r.settle * 100))
        end
    end
    os.exit(0)
end

---------------------------------------------------------------------------------------------------
-- --flow FILE.raw [W H] [mode,...]: the Flow modes' rectangle merge on real decoded frames (same input as
-- --clip), round-38 merge ("legacy") against the round-39 cost merge at several per-update costs.
-- Panel model: every fast rectangle is dithered as the driver would by default (cfa=false modes: luma
-- ordered/Bayer fixed to the glass; colour: per-channel Floyd-Steinberg inside the rectangle) and compared
-- with the model's panel state; a settle redraw sets its pixels to "16-level" (any later fast update of
-- them flips them all). Reported per displayed frame: updates (fast + settle), the most in one frame,
-- frames at the cap, blocks deferred, area driven by fast updates, idle blocks bridged, pixels flipped,
-- settle area, the most updates in flight at once (waveform times A2 0.13 s / DU 0.27 s / 16-level
-- 0.47 s; the hwtcon has 63 LUTs), and present()'s Lua time per frame (no-op driver, median of 3 runs).
---------------------------------------------------------------------------------------------------
if arg[1] == "--flow" then
    local E = NEW
    local path, cw, ch = arg[2], tonumber(arg[3] or 536), tonumber(arg[4] or 302)
    local only = arg[5]
    local f = assert(io.open(path, "rb"))
    local raw = f:read("*a"); f:close()
    local fsz = cw * ch * 4
    local nf = math.floor(#raw / fsz)
    if os.getenv("FLOW_FRAMES") then nf = math.min(nf, tonumber(os.getenv("FLOW_FRAMES"))) end
    local VX, VY, VW, VH = 0, 200, cw * 2, ch * 2
    local caps, gcaps = {}, {}
    for i = 1, nf do
        local b = BB.new(cw, ch, BB.TYPE_BBRGB32)
        ffi.copy(b.data, raw:sub((i - 1) * fsz + 1, i * fsz), fsz)
        caps[i] = b
        -- grey copy (the grey modes' CSS makes Chromium send grey pixels)
        local gb = BB.new(cw, ch, BB.TYPE_BBRGB32)
        for k = 0, cw * ch - 1 do
            local o = k * 4
            local l = math.floor((b.data[o] * 19 + b.data[o + 1] * 183 + b.data[o + 2] * 54) / 256)
            gb.data[o], gb.data[o + 1], gb.data[o + 2], gb.data[o + 3] = l, l, l, 255
        end
        gcaps[i] = gb
    end
    raw = nil
    local fb = Screen.bb
    local tmp = ffi.new("uint8_t[?]", VW * VH * 4)
    local e0, e1 = ffi.new("int32_t[?]", (VW + 2) * 3), ffi.new("int32_t[?]", (VW + 2) * 3)
    local function fsDither(buf, w, h)
        ffi.fill(e0, (VW + 2) * 12); ffi.fill(e1, (VW + 2) * 12)
        local cur, nxt = e0, e1
        for y = 0, h - 1 do
            local row = buf + y * w * 4
            for x = 0, w - 1 do
                for k = 0, 2 do
                    local v = row[x * 4 + k] + math.floor(cur[(x + 1) * 3 + k] / 16)
                    local o = v >= 128 and 255 or 0
                    row[x * 4 + k] = o
                    local e = v - o
                    cur[(x + 2) * 3 + k] = cur[(x + 2) * 3 + k] + 7 * e
                    nxt[x * 3 + k] = nxt[x * 3 + k] + 3 * e
                    nxt[(x + 1) * 3 + k] = nxt[(x + 1) * 3 + k] + 5 * e
                    nxt[(x + 2) * 3 + k] = nxt[(x + 2) * 3 + k] + e
                end
            end
            cur, nxt = nxt, cur
            ffi.fill(nxt, (VW + 2) * 12)
        end
    end
    local DUR = { A2 = 0.13, DU = 0.27, settle = 0.47 }
    local function setup(key, cfg)
        E.flow_bbox, E.a2_prep = 0, cfg.prep or false
        E.flow_merge = cfg.merge
        E.flow_rect_cost = cfg.cost or E.FLOW_RECT_COST
        E.flow_settle_early = cfg.early or 0
        return E.new(), E.BY_KEY[key], E.BY_KEY[key].grey and gcaps or caps
    end
    local function model(key, cfg)
        local eng, mode, src = setup(key, cfg)
        local nch = mode.cfa and 3 or 1
        local stt = ffi.new("uint8_t[?]", VW * VH * nch); ffi.fill(stt, VW * VH * nch, 2)
        -- ghosting proxy: fast-waveform flips of each pixel since its last settle redraw
        local gh = ffi.new("uint16_t[?]", VW * VH)
        local r = { frames = 0, upd = 0, fast = 0, hq = 0, max = 0, capped = 0, deferred = 0, hqdef = 0, area = 0,
            bridged = 0, flips = 0, settle = 0, inflight = 0, fullf = 0, sbr = 0, onebit = 0, hqback = 0, ghost = 0 }
        local per, clock = 0, 10
        local live = {} -- end times of updates in flight
        local function track(kind)
            local t = fake or clock
            local k = 0
            for j = #live, 1, -1 do if live[j] <= t then table.remove(live, j) end end
            live[#live + 1] = t + DUR[kind]
            k = #live
            if k > r.inflight then r.inflight = k end
        end
        local function hook(kind)
            return function(_, x, y, w, h)
                per = per + 1
                local x0, y0 = x - VX, y - VY
                w, h = math.min(w, VW - x0), math.min(h, VH - y0)
                if x0 < 0 or y0 < 0 or w <= 0 or h <= 0 then return end
                if kind == "full" then kind = "settle"; r.fullf = r.fullf + 1 end
                track(kind)
                if kind == "settle" then
                    for j = 0, h - 1 do ffi.fill(stt + ((y0 + j) * VW + x0) * nch, w * nch, 2); ffi.fill(gh + (y0 + j) * VW + x0, w * 2) end
                    r.settle = r.settle + w * h
                    return
                end
                for j = 0, h - 1 do ffi.copy(tmp + j * w * 4, fb.data + (y + j) * fb.stride + x * 4, w * 4) end
                if mode.cfa then fsDither(tmp, w, h)
                else E.ditherRect(tmp, w * 4, 0, 0, w, h, "bayer", "threshold", 1, true, 16, 0, x, y) end
                local fl = 0
                for j = 0, h - 1 do
                    local srow = stt + ((y0 + j) * VW + x0) * nch
                    local trow = tmp + j * w * 4
                    local grow = gh + (y0 + j) * VW + x0
                    for i = 0, w - 1 do
                        local f0 = fl
                        for k = 0, nch - 1 do
                            local nb = trow[i * 4 + k] == 255 and 1 or 0
                            if srow[i * nch + k] ~= nb then srow[i * nch + k] = nb; fl = fl + 1 end
                        end
                        if fl > f0 and grow[i] < 65535 then grow[i] = grow[i] + 1 end
                    end
                end
                r.flips = r.flips + fl / nch
            end
        end
        Screen.refreshA2, Screen.refreshFast = hook("A2"), hook("DU")
        Screen.refreshPartial, Screen.refreshFull = hook("settle"), hook("full")
        local pool, last, prev = E.newDecoder(), nil, nil
        for i = 1, nf do
            clock = clock + 4 / 30; fake = clock
            local img = E.upscale(src[i], VW, VH, pool, last); last = img
            per = 0
            eng:present(img, prev, VX, VY, VX, VY, VW, VH, mode, { hq = i == 1 })
            fake = nil
            prev = img
            if i > 1 then
                local s = eng.flow_stats or {}
                r.frames = r.frames + 1
                r.upd = r.upd + per
                if per > r.max then r.max = per end
                if per >= (mode.maxrects or 16) then r.capped = r.capped + 1 end
                r.fast, r.hq = r.fast + (s.fast or 0), r.hq + (s.hq or 0)
                r.deferred, r.hqdef = r.deferred + (s.deferred or 0), r.hqdef + (s.hq_deferred or 0)
                -- settle redraws due but not sent this frame (legacy skips the pass at the cap without counting)
                r.hqback = r.hqback + (s.hqwant or 0) - (s.hq_sent or 0)
                r.bridged = r.bridged + (s.bridged or 0)
                r.sbr = r.sbr + (s.settled_bridged or 0)
                r.area = r.area + (eng.changed or 0)
                -- share of the picture showing a 1-bit (fast) picture, not a settled one (sampled)
                local on, tot = 0, 0
                for y = 1, VH - 1, 4 do
                    local row = stt + y * VW * nch
                    for x = 1, VW - 1, 4 do tot = tot + 1; if row[x * nch] ~= 2 then on = on + 1 end end
                end
                local gs = 0
                for y = 1, VH - 1, 4 do for x = 1, VW - 1, 4 do gs = gs + gh[y * VW + x] end end
                r.ghost = r.ghost + gs / tot
                r.onebit = r.onebit + on / tot
            end
        end
        return r
    end
    local function timing(key, cfg)
        local eng, mode, src = setup(key, cfg)
        for _, k in ipairs({ "refreshA2", "refreshFast", "refreshFull", "refreshPartial" }) do Screen[k] = function() end end
        local pool, last, prev = E.newDecoder(), nil, nil
        local imgs = {}
        -- upscale outside the timed part (two pooled buffers: keep our own copies)
        for i = 1, nf do
            local img = E.upscale(src[i], VW, VH, pool, last); last = img
            local c = BB.new(VW, VH, BB.TYPE_BBRGB32); ffi.copy(c.data, img.data, VW * VH * 4); imgs[i] = c
        end
        local tot, clock = 0, 10
        for i = 1, nf do
            clock = clock + 4 / 30; fake = clock
            local t0 = realclock()
            eng:present(imgs[i], prev, VX, VY, VX, VY, VW, VH, mode, { hq = i == 1 })
            if i > 1 then tot = tot + realclock() - t0 end
            fake = nil
            prev = imgs[i]
        end
        return tot / math.max(1, nf - 1) * 1000
    end
    local name = path:match("([^/]+)$")
    print(string.format("clip %s: %d frames %dx%d -> %dx%d, 7.5 fps", name, nf, cw, ch, VW, VH))
    local cfgs = {
        { label = "legacy", merge = "legacy" },
        { label = "cost 0", merge = "cost", cost = 0 },
        { label = "cost 2", merge = "cost", cost = 2 },
        { label = "cost 3", merge = "cost", cost = 3 },
        { label = "cost 4", merge = "cost", cost = 4 },
        { label = "cost 6", merge = "cost", cost = 6 },
        { label = "cost 8", merge = "cost", cost = 8 },
    }
    if os.getenv("FLOW_OPT") then
        cfgs[#cfgs + 1] = { label = "4+early.5", merge = "cost", cost = 4, early = 0.5 }
    end
    if os.getenv("FLOW_PREP") then
        cfgs[#cfgs + 1] = { label = "legacy+prep", merge = "legacy", prep = true }
        cfgs[#cfgs + 1] = { label = "cost 4+prep", merge = "cost", cost = 4, prep = true }
    end
    local px = VW * VH
    print("  mode       merge        upd/f  max  fast  settle  @cap  defer/f hq-wait/f  area%  bridged/f (settled)  flips%   settle%  flips+settle%  1-bit%  ghost  inflight  Lua ms/f")
    for key in (only or "flow,flowcolor,flowgrey"):gmatch("[^,]+") do
        for _, cfg in ipairs(cfgs) do
            local r = model(key, cfg)
            local ts = {}
            for k = 1, 3 do ts[k] = timing(key, cfg) end
            local n = math.max(1, r.frames)
            print(string.format("  %-10s %-11s %6.2f %4d %5.2f %6.2f %5d %7.2f %9.2f %6.1f %10.2f (%5.2f) %7.2f %8.2f %12.2f %7.1f %6.2f %8d %9.3f",
                key, cfg.label, r.upd / n, r.max, r.fast / n, r.hq / n, r.capped, r.deferred / n, r.hqback / n, r.area / n * 100,
                r.bridged / n, r.sbr / n, r.flips / n / px * 100, r.settle / n / px * 100, (r.flips + r.settle) / n / px * 100, r.onebit / n * 100, r.ghost / n,
                r.inflight, median(ts)))
        end
    end
    E.flow_merge, E.flow_rect_cost, E.a2_prep, E.flow_settle_early = "cost", E.FLOW_RECT_COST, false, 0
    os.exit(0)
end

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
-- round 38 experiments (off by default): software ordered dither of a framebuffer rectangle (what
-- rawSubmit does with E.sw_dither on: save, dither, and the restore after the driver took it), and present()
-- with the latency log on
if not OLD then
    local fb = Screen.bb
    for _, v in ipairs({ { "bluenoise", "threshold", true, "colour" }, { "bayer", "threshold", true, "colour" },
        { "bluenoise", "threshold", false, "luma" }, { "bluenoise", "offset", true, "offset" } }) do
        stage(string.format("sw dither %s %s 1072x604", v[1], v[4]), 6, function(E)
            local eng = E.new()
            return function()
                E.sw_dither, E.sw_dither_kind = v[1], v[2]
                eng:swDither(fb, 0, 200, 1072, 604, v[3]); eng:swRestore()
                E.sw_dither, E.sw_dither_kind = "off", "threshold"
            end, function(i) fb:blitFrom(full[(i - 1) % 3 + 1], 0, 200, 0, 0, 1072, 604) end
        end)
    end
    stage("ditherRect only bluenoise colour", 6, function(E)
        return function() E.ditherRect(fb.data, fb.stride, 0, 200, 1072, 604, "bluenoise", "threshold", 1, false) end,
            function(i) fb:blitFrom(full[(i - 1) % 3 + 1], 0, 200, 0, 0, 1072, 604) end
    end)
    for _, key in ipairs({ "flowcolor", "fastcolor" }) do
        stage("present " .. key .. " + latency log", 12, function(E)
            local eng, mode, fi, clock = E.new(), E.BY_KEY[key], 0, 0
            return function()
                E.lat_log = "on"
                fi = fi + 1; clock = clock + 0.05; fake = clock
                eng:present(full[(fi - 1) % 3 + 1], full[(fi - 2) % 3 + 1], 0, 200, 0, 200, 1072, 604, mode, { hq = fi == 1 })
                fake = nil
                E.lat_log = "off"
            end
        end)
    end
end
if OLD then print(diffs == 0 and "all outputs identical" or (diffs .. " stage(s) with different output")) end
