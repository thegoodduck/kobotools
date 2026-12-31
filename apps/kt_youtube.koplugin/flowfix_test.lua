-- kt_youtube: the Flow modes' round-39 rectangle merge (ktyt_eink.lua, E.flow_merge = "cost"), on a
-- stand-in for the Kobo's MTK hwtcon driver (SEND_UPDATE and the waits mocked, fake clock), like
-- einkx_test.lua. Checks, on every frame of several synthetic videos and rectangle caps:
--   * no fast (A2/DU) rectangle holds a settled block (one showing its 16-level picture) or a block
--     whose previous update is still running; no two updates of one frame overlap
--   * never more updates per frame than the mode's maxrects
--   * every block that changed is covered by a fast update this frame or explicitly deferred (dirty);
--     every settle that was due is sent or still pending (g.hq); a deferred settle never comes back as a
--     fast update; when the picture stops, everything ends up shown and settled
--   * mergeCost on random grids: covers every wanted block once, no forbidden block, no overlap, never
--     costs more than the plain runs it starts from, and stays close to the optimum on small grids
--   * the round-38 merge ("legacy") did bridge settled blocks in the same videos (the bug this fixes)
-- Run from the repo root:  luajit apps/kt_youtube.koplugin/flowfix_test.lua
local ffi = require("ffi")
local bit = require("bit")

local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

---------------------------------------------------------------------------------------------------
-- stand-ins (as in einkx_test.lua)
---------------------------------------------------------------------------------------------------
local BB = { TYPE_BB8 = 1, TYPE_BBRGB24 = 4, TYPE_BBRGB32 = 5 }
local M = {}
M.__index = M
function BB.new(w, h, t)
    t = t or BB.TYPE_BB8
    local bpp = t == BB.TYPE_BBRGB32 and 4 or 1
    return setmetatable({ w = w, h = h, t = t, bpp = bpp, stride = w * bpp, data = ffi.new("uint8_t[?]", w * bpp * h) }, M)
end
function M:getWidth() return self.w end
function M:getHeight() return self.h end
function M:getType() return self.t end
function M:free() end
function M:blitFrom(src, dx, dy, sx, sy, w, h)
    w, h = math.min(w, src.w - sx, self.w - dx), math.min(h, src.h - sy, self.h - dy)
    if w <= 0 or h <= 0 or sx < 0 or sy < 0 or dx < 0 or dy < 0 then return end
    for j = 0, h - 1 do
        ffi.copy(self.data + (dy + j) * self.stride + dx * self.bpp, src.data + (sy + j) * src.stride + sx * src.bpp, w * self.bpp)
    end
end
function M:getBoundedRect(x, y, w, h, a)
    local x1, y1 = math.min(self.w, x + w), math.min(self.h, y + h)
    x, y = math.max(0, x), math.max(0, y)
    if a then
        x, y = x - x % a, y - y % a
        x1, y1 = math.min(self.w, x1 + (a - x1 % a) % a), math.min(self.h, y1 + (a - y1 % a) % a)
    end
    return x, y, x1 - x, y1 - y
end
function M:getPhysicalRect(x, y, w, h) return x, y, w, h end
pcall(ffi.cdef, [[
struct hwtcon_rect { uint32_t top; uint32_t left; uint32_t width; uint32_t height; };
struct hwtcon_update_data { struct hwtcon_rect update_region; uint32_t waveform_mode; uint32_t update_mode;
  uint32_t update_marker; unsigned flags; int dither_mode; };
]])
local clock = 100
local drv, sends = {}, {}
local DUR = { [1] = 0.27, [6] = 0.13 }
local Screen = { bb = BB.new(352, 256, BB.TYPE_BBRGB32), fd = 3 }
function Screen:isBGRFrameBuffer() return true end
function Screen:isColorEnabled() return true end
local marker_n = 0
function Screen:_get_next_marker() marker_n = marker_n + 1; return marker_n end
Screen.mech_wait_update_submission = function(_, m) local d = drv[m]; if d and clock < d.taken then clock = d.taken end end
Screen.mech_wait_update_complete = function(_, m) local d = drv[m]; if d and clock < d.done then clock = d.done end end
for _, k in ipairs({ "refreshA2", "refreshFast", "refreshFull", "refreshPartial" }) do Screen[k] = function() end end
_G.KT_SEND = function(_, d)
    local r = d.update_region
    drv[d.update_marker] = { taken = clock + 0.003, done = clock + (DUR[d.waveform_mode] or 0.45) }
    sends[#sends + 1] = { x = r.left, y = r.top, w = r.width, h = r.height, wfm = d.waveform_mode, t = clock,
        done = drv[d.update_marker].done }
    return 0
end
local Device = { screen = Screen, mtk = true }
function Device:isMTK() return self.mtk end
package.loaded["ffi/blitbuffer"] = BB
package.loaded["device"] = Device
package.loaded["logger"] = { warn = function() end, info = function() end, dbg = function() end }
package.loaded["ffi/util"] = { getTimestamp = function() return clock end }
local function here()
    local d = (arg and arg[0] or ""):match("^(.*/)")
    if d then return d end
    local f = io.open("ktyt_eink.lua")
    if f then f:close(); return "" end
    return "apps/kt_youtube.koplugin/"
end
local fsrc = assert(io.open(here() .. "ktyt_eink.lua", "rb")):read("*a")
local src, k = fsrc:gsub("C%.ioctl%(fb%.fd, C%.HWTCON_SEND_UPDATE, d%)", "KT_SEND(fb.fd, d)")
assert(k == 1, "SEND_UPDATE call not found")
local E = assert(loadstring(src, "=ktyt_eink"))()
local W = E.W
local function defaults() E.configure(function(_, d) return d end); E.dither_algo, E.wait_complete = "auto", true end
defaults()

---------------------------------------------------------------------------------------------------
-- synthetic videos (video at (16, 32), 320x192 = 10x6 blocks of 32 px)
---------------------------------------------------------------------------------------------------
local VX, VY, VW, VH = 16, 32, 320, 192
local function lcg(s) return (s * 1103515245 + 12345) % 2147483648 end
-- kind "band": a diagonal band sweeping across (a staircase of changed blocks), a static logo, grain;
-- "scatter": random blocks flip now and then over a still picture (slow zoom / many small changes);
-- "stop": the band for `moving` frames, then a still picture
local function makeFrame(kind, i, moving)
    local b = BB.new(VW, VH, BB.TYPE_BBRGB32)
    local p = b.data
    local seed = 7
    local t = i
    if kind == "stop" and i > moving then t = moving end
    for y = 0, VH - 1 do
        for x = 0, VW - 1 do
            seed = lcg(seed)
            local v = (x + y * 2) % 200 + 20
            if kind ~= "scatter" then
                local d = x + y - t * 21
                if d >= 0 and d < 70 then v = 255 - v end              -- diagonal band
            else
                local bx, by = math.floor(x / 32), math.floor(y / 32)
                local h = lcg(lcg(bx * 131 + by * 977 + math.floor(t / 2) * 7919))
                if math.floor(h / 65536) % 5 == 0 then v = 255 - v end   -- a fifth of the blocks flip
            end
            if x >= 224 and x < 288 and y < 64 then v = 40 end           -- static logo
            for c = 0, 2 do p[y * b.stride + x * 4 + c] = (v + c * 30 + math.floor(seed / 65536) % 5) % 256 end
            p[y * b.stride + x * 4 + 3] = 255
        end
    end
    return b
end

-- one run: present `steps` frames every dt seconds and check the invariants on every frame
local function run(key, kind, opts)
    opts = opts or {}
    local mode = {}
    for k2, v in pairs(E.BY_KEY[key]) do mode[k2] = v end
    if opts.maxrects then mode.maxrects = opts.maxrects end
    Screen.bb = BB.new(352, 256, BB.TYPE_BBRGB32)
    drv, sends, marker_n = {}, {}, 0
    clock = 100
    local eng = E.new()
    local steps, dt = opts.steps or 40, opts.dt or 0.1
    local frames = {}
    local res = { maxsent = 0, settled_bridged = 0, deferred = 0, hq_deferred = 0, fail = {}, frames = 0, rects = 0 }
    local function fail(what) if not res.fail[what] then res.fail[what] = true; res.fail[#res.fail + 1] = what end end
    local prev
    local blockDone = {} -- when the mock driver finishes the last update of each block
    for i = 1, steps do
        clock = clock + dt
        local img = frames[i] or makeFrame(kind, i, opts.moving or 1e9)
        frames[i] = img
        local g = eng.grid
        local pre
        if g and eng.shown then
            -- what the engine knows before this frame: busy/hq/dirty per block, and the panel copy
            pre = { busy = {}, hq = {}, dirty = {}, changed = {} }
            local nb = g.nc * g.nr
            for j = 1, nb do pre.busy[j], pre.hq[j], pre.dirty[j] = g.busy[j], g.hq[j], g.dirty[j] end
            local thresh = mode.thresh or 12
            for r = 0, g.nr - 1 do for c = 0, g.nc - 1 do
                local j = r * g.nc + c + 1
                local mx, mean = E._t.blockDiff(img, eng.shown, 4, c * 32, r * 32, c * 32 + 31, r * 32 + 31)
                pre.changed[j] = pre.dirty[j] or mx > thresh * 3 or mean > thresh
            end end
        end
        sends = {}
        eng:present(img, prev, VX, VY, VX, VY, VW, VH, mode, { hq = i == 1 })
        prev = img
        g = eng.grid
        local st = eng.flow_stats
        if pre and st then
            res.frames = res.frames + 1
            res.rects = res.rects + #sends
            if #sends > res.maxsent then res.maxsent = #sends end
            if #sends > mode.maxrects then fail("more updates than maxrects") end
            res.settled_bridged = res.settled_bridged + st.settled_bridged
            res.deferred, res.hq_deferred = res.deferred + st.deferred, res.hq_deferred + st.hq_deferred
            local nb = g.nc * g.nr
            local fastc, hqc = {}, {}
            for a = 1, #sends do
                local s = sends[a]
                if s.x % 32 ~= VX % 32 or s.y % 32 ~= VY % 32 or s.w % 32 ~= 0 or s.h % 32 ~= 0 then fail("rectangle not on the block grid") end
                for b2 = a + 1, #sends do
                    local q = sends[b2]
                    if s.x < q.x + q.w and q.x < s.x + s.w and s.y < q.y + q.h and q.y < s.y + s.h then fail("two updates of one frame overlap") end
                end
                local fast = s.wfm == W.A2 or s.wfm == W.DU
                for yy = s.y, s.y + s.h - 1, 32 do for xx = s.x, s.x + s.w - 1, 32 do
                    local j = math.floor((yy - VY) / 32) * g.nc + math.floor((xx - VX) / 32) + 1
                    -- (the engine's own time is between the clock before and after present())
                    if pre.busy[j] > clock + 1e-9 then fail("update over a block still in flight") end
                    if (blockDone[j] or 0) > s.t + 1e-9 then fail("update over a block the driver is still driving") end
                    blockDone[j] = s.done
                    if fast then
                        fastc[j] = true
                        if not g.want[j] and not pre.hq[j] then fail("settled block in a fast rectangle") end
                    else
                        hqc[j] = true
                        if not g.hqwant[j] and E.flow_settle_early == 0 then fail("settle rectangle holds a block that was not due") end
                    end
                end end
            end
            for j = 1, nb do
                if pre.changed[j] and not fastc[j] and not g.dirty[j] then fail("changed block neither sent nor deferred") end
                if g.dirty[j] and not pre.dirty[j] and not pre.changed[j] then fail("block marked dirty without a change (a deferred settle?)") end
                if g.want[j] and not fastc[j] and not g.dirty[j] then fail("wanted block dropped") end
                if g.hqwant[j] and not hqc[j] and not g.hq[j] then fail("due settle dropped") end
                if fastc[j] and hqc[j] then fail("block sent fast and settled in one frame") end
            end
        end
    end
    -- the picture has stopped: everything shown and settled?
    if opts.moving then
        local g = eng.grid
        local ok = true
        for j = 1, g.nc * g.nr do if g.dirty[j] or g.hq[j] then ok = false end end
        -- and nothing left that the engine would see as changed (sub-threshold leftovers stay, by design)
        local last = frames[steps]
        local thresh = mode.thresh or 12
        for r = 0, g.nr - 1 do for c = 0, g.nc - 1 do
            local mx, mean = E._t.blockDiff(last, eng.shown, 4, c * 32, r * 32, c * 32 + 31, r * 32 + 31)
            if mx > thresh * 3 or mean > thresh then ok = false end
        end end
        res.final = ok
    end
    return res
end

---------------------------------------------------------------------------------------------------
-- 1. invariants on every frame, every Flow mode, normal and tight caps
---------------------------------------------------------------------------------------------------
do
    local legacy_sb = 0
    for _, key in ipairs({ "flow", "flowcolor", "flowgrey" }) do
        for _, kind in ipairs({ "band", "scatter" }) do
            for _, cap in ipairs({ false, 6, 2 }) do
                for _, dt in ipairs({ 0.1, 0.045 }) do
                    local label = string.format("%s %s cap %s dt %.3f", key, kind, tostring(cap or 40), dt)
                    local r = run(key, kind, { maxrects = cap or nil, dt = dt })
                    check(#r.fail == 0, label .. ": " .. (#r.fail == 0 and "ok" or table.concat(r.fail, "; ")))
                    check(r.frames > 30 and r.settled_bridged == 0, label .. ": no settled block bridged (" .. r.settled_bridged .. ")")
                    if cap == 2 then check(r.deferred + r.hq_deferred > 0, label .. ": the tight cap does defer (" .. r.deferred .. "+" .. r.hq_deferred .. ")") end
                end
            end
        end
        -- the band stops: within 3 s everything is shown and settled, also with a tight cap
        for _, cap in ipairs({ false, 3 }) do
            local r = run(key, "stop", { moving = 15, steps = 45, maxrects = cap or nil })
            check(#r.fail == 0 and r.final, key .. " stop cap " .. tostring(cap or 40) .. ": everything shown and settled at the end"
                .. (#r.fail > 0 and (" (" .. table.concat(r.fail, "; ") .. ")") or ""))
        end
        -- early settle (opt-in) keeps the invariants
        E.flow_settle_early = 0.5
        local r = run(key, "band", { maxrects = 6 })
        check(#r.fail == 0 and r.settled_bridged == 0, key .. " early settle: invariants hold")
        E.flow_settle_early = 0
        -- a2_prep with the new merge
        E.a2_prep = true
        r = run(key, "band", {})
        check(#r.fail == 0 and r.settled_bridged == 0, key .. " a2_prep: invariants hold" .. (#r.fail > 0 and (" (" .. table.concat(r.fail, "; ") .. ")") or ""))
        E.a2_prep = false
        -- the round-38 merge on the same videos: it did sweep settled blocks into fast rectangles
        E.flow_merge = "legacy"
        for _, kind in ipairs({ "band", "scatter" }) do legacy_sb = legacy_sb + run(key, kind, {}).settled_bridged end
        E.flow_merge = "cost"
    end
    check(legacy_sb > 0, "legacy merge bridged settled blocks in the same videos (" .. legacy_sb .. ")")
end

---------------------------------------------------------------------------------------------------
-- 2. fewer rectangles than the round-38 merge on the staircase video
---------------------------------------------------------------------------------------------------
do
    local r1 = run("flow", "band", { steps = 60 })
    E.flow_merge = "legacy"
    local r0 = run("flow", "band", { steps = 60 })
    E.flow_merge = "cost"
    check(r1.rects < r0.rects, string.format("band video: %.2f updates per frame (legacy %.2f)", r1.rects / r1.frames, r0.rects / r0.frames))
end

---------------------------------------------------------------------------------------------------
-- 3. mergeCost on random grids
---------------------------------------------------------------------------------------------------
local mergeCost = E._t.mergeCost
local function objective(rects, cost)
    local s = 0
    for _, rc in ipairs(rects) do s = s + cost + (rc.c1 - rc.c0 + 1) * (rc.r1 - rc.r0 + 1) end
    return s
end
-- plain runs (no bridging), what step 1 gives at cost 0
local function runsOnly(g, want)
    local out = {}
    for r = 0, g.nr - 1 do
        local c = 0
        while c < g.nc do
            if want[r * g.nc + c + 1] then
                local c0 = c
                while c + 1 < g.nc and want[r * g.nc + c + 2] do c = c + 1 end
                out[#out + 1] = { c0 = c0, c1 = c, r0 = r, r1 = r }
            end
            c = c + 1
        end
    end
    return out
end
-- exact optimum by search (small grids only): disjoint rectangles over wanted + bridgeable blocks
local function optimum(g, want, br, cost)
    local nc, nr = g.nc, g.nr
    local cov = {}
    local best = math.huge
    local function legal(c0, c1, r0, r1)
        for r = r0, r1 do for c = c0, c1 do
            local i = r * nc + c + 1
            if cov[i] or not (want[i] or br[i]) then return false end
        end end
        return true
    end
    local function rec(acc)
        if acc >= best then return end
        local first
        for i = 1, nc * nr do if want[i] and not cov[i] then first = i; break end end
        if not first then best = acc; return end
        local fr, fc = math.floor((first - 1) / nc), (first - 1) % nc
        for r0 = 0, fr do for r1 = fr, nr - 1 do for c0 = 0, fc do for c1 = fc, nc - 1 do
            if legal(c0, c1, r0, r1) then
                for r = r0, r1 do for c = c0, c1 do cov[r * nc + c + 1] = true end end
                rec(acc + cost + (c1 - c0 + 1) * (r1 - r0 + 1))
                for r = r0, r1 do for c = c0, c1 do cov[r * nc + c + 1] = nil end end
            end
        end end end end
    end
    rec(0)
    return best
end
do
    local seed = 12345
    local function rnd(m) seed = lcg(seed); return math.floor(seed / 65536) % m end
    local okc, okf, oko, oks, okcap = true, true, true, true, true
    local worst, rsum, rn = 1, 0, 0
    for t = 1, 400 do
        local small = t <= 150
        local g = { nc = small and 4 or (4 + rnd(30)), nr = small and 3 or (2 + rnd(20)) }
        local want, br = {}, {}
        local pw, pb = 2 + rnd(6), 1 + rnd(5)
        for i = 1, g.nc * g.nr do
            local v = rnd(10)
            want[i] = v < pw
            br[i] = not want[i] and v < pw + pb
        end
        local cost = ({ 0, 1, 2, 4, 8, 2.5 })[rnd(6) + 1]
        local cap = small and 40 or ({ 40, 8, 3 })[rnd(3) + 1]
        local rects = mergeCost(g, want, function(i) return br[i] end, cost, cap)
        local cnt = {}
        for _, rc in ipairs(rects) do
            for r = rc.r0, rc.r1 do for c = rc.c0, rc.c1 do
                local i = r * g.nc + c + 1
                cnt[i] = (cnt[i] or 0) + 1
                if not (want[i] or br[i]) then okf = false end
            end end
        end
        local nwant = 0
        for i = 1, g.nc * g.nr do
            if want[i] then nwant = nwant + 1; if cnt[i] ~= 1 then okc = false end end
            if (cnt[i] or 0) > 1 then oko = false end
        end
        local nsum = 0
        for _, rc in ipairs(rects) do nsum = nsum + rc.n end
        if nsum ~= nwant then okc = false end
        local base = runsOnly(g, want)
        if #rects <= cap and #base <= cap and objective(rects, cost) > objective(base, cost) + 1e-9 then oks = false end
        if #rects > cap then
            -- over the cap only if no legal merge was left: every pair's box holds a forbidden block or a third rectangle
            for a = 1, #rects do for b = a + 1, #rects do
                local A, B = rects[a], rects[b]
                local c0, c1, r0, r1 = math.min(A.c0, B.c0), math.max(A.c1, B.c1), math.min(A.r0, B.r0), math.max(A.r1, B.r1)
                local legal = true
                for r = r0, r1 do for c = c0, c1 do
                    local i = r * g.nc + c + 1
                    if not (want[i] or br[i]) then legal = false end
                end end
                for k2 = 1, #rects do
                    local K = rects[k2]
                    if k2 ~= a and k2 ~= b and K.c0 <= c1 and c0 <= K.c1 and K.r0 <= r1 and r0 <= K.r1 then legal = false end
                end
                if legal then okcap = false end
            end end
        end
        if small and nwant > 0 then
            local opt = optimum(g, want, br, cost)
            local ratio = objective(rects, cost) / opt
            if ratio > worst then worst = ratio end
            rsum, rn = rsum + ratio, rn + 1
        end
    end
    check(okc, "mergeCost: every wanted block covered exactly once")
    check(okf, "mergeCost: no forbidden block in any rectangle")
    check(oko, "mergeCost: rectangles never overlap")
    check(oks, "mergeCost: never costs more than the plain runs")
    check(okcap, "mergeCost: over the cap only when no legal merge is left")
    if os.getenv("FLOWFIX_V") then print(string.format("optimum ratio: worst %.3f, mean %.3f over %d grids", worst, rsum / rn, rn)) end
    check(worst <= 1.35, string.format("mergeCost: within %.2fx of the optimum on 150 small grids", worst))
    -- examples
    local g = { nc = 5, nr = 3 }
    local T, F = true, false
    -- a staircase over bridgeable blocks: one rectangle at cost 4, three at cost 0
    local want = { T, T, F, F, F,  F, T, T, F, F,  F, F, T, T, F }
    local br = { F, F, T, F, F,  T, F, F, T, F,  F, T, F, F, F }
    local r4 = mergeCost(g, want, function(i) return br[i] end, 4, 40)
    local r0 = mergeCost(g, want, function(i) return br[i] end, 0, 40)
    check(#r0 == 3 and #r4 == 2, "mergeCost: staircase " .. #r0 .. " rectangles at cost 0, " .. #r4 .. " at cost 4")
    -- a forbidden block in the middle is never covered: two rectangles whatever the cost
    want = { T, T, T, T, T,  T, T, F, T, T,  T, T, T, T, T }
    local r8 = mergeCost(g, want, nil, 8, 40)
    local hole = false
    for _, rc in ipairs(r8) do if rc.c0 <= 2 and rc.c1 >= 2 and rc.r0 <= 1 and rc.r1 >= 1 then hole = true end end
    check(not hole and #r8 <= 4, "mergeCost: a ring around a forbidden block (" .. #r8 .. " rectangles, hole kept)")
    -- the cap forces merges when they are legal
    want = { T, F, T, F, T,  F, F, F, F, F,  T, F, T, F, T }
    br = { F, T, F, T, F,  T, T, T, T, T,  F, T, F, T, F }
    local rc1 = mergeCost(g, want, function(i) return br[i] end, 0, 1)
    check(#rc1 == 1 and rc1[1].n == 6, "mergeCost: cap 1 merges six scattered blocks into one box")
end

---------------------------------------------------------------------------------------------------
-- 4. settings
---------------------------------------------------------------------------------------------------
do
    defaults()
    check(E.flow_merge == "cost" and E.flow_rect_cost == 4 and E.flow_settle_early == 0 and E.activeOptions() == "",
        "defaults: cost merge, update cost 4, no early settle, nothing listed as an experiment")
    local vals = { flow_merge = "legacy", flow_rect_cost = 6, flow_settle_early = 0.5 }
    E.configure(function(k2, d) local v = vals[k2]; if v == nil then return d end return v end)
    check(E.flow_merge == "legacy" and E.flow_rect_cost == 6 and E.flow_settle_early == 0.5, "configure: values read")
    check(E.activeOptions():find("round%-38 Flow merge") and E.activeOptions():find("Flow update cost 6")
        and E.activeOptions():find("early settle 50%%"), "activeOptions lists them: " .. E.activeOptions())
    vals = { flow_merge = "best", flow_rect_cost = -1, flow_settle_early = 2 }
    E.configure(function(k2, d) local v = vals[k2]; if v == nil then return d end return v end)
    check(E.flow_merge == "cost" and E.flow_rect_cost == 4 and E.flow_settle_early == 0, "configure: bad values fall back to the defaults")
    defaults()
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
