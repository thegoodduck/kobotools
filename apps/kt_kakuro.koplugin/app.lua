-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

-- font sizes in real pixels (KOReader scales font sizes by DPI)
function K.fs(px)
    return px / (Screen:scaleBySize(100) / 100)
end

-- cached centered text drawing
local tcache = {}
function K.text(text, px, white, bold)
    local key = text .. "|" .. px .. "|" .. (white and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = tcache[key]
    if not tw then
        tw = TextWidget:new{
            text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
            fgcolor = white and WHITE or BLACK,
        }
        tcache[key] = tw
    end
    return tw
end

function K.drawText(bb, text, px, x, y, w, h, white, bold)
    local tw = K.text(text, px, white, bold)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

-- thick line made from stamped squares
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local half = math.floor(t / 2)
    for i = 0, n, 2 do
        bb:paintRect(math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color)
    end
end

-- persistent settings (nil-safe)
function K.settings(app)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local LuaSettings = require("luasettings")
        return LuaSettings:open(KT.dataDir(app) .. "/state.lua")
    end)
    if ok then return res end
    return nil
end

-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        paint(self, bb, x, y)
    end
    function b:onTapBoard(_, ges)
        if on_tap then on_tap(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then on_hold(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

-- status line
function K.status(w, h, px)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px)), bold = true, max_width = w - 40 }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return {
        widget = cc,
        set = function(text) tw:setText(text) end,
    }
end

-- row of equally wide buttons. specs: { {text=, callback=, [invert=bool]}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = Blitbuffer.ColorRGB32(238, 224, 255, 0xFF),
            callback = sp.callback,
        }
        if sp.invert then btn.frame.invert = true end
        btns[i] = btn
        hg[#hg + 1] = btn
        if i < n then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    hg.buttons = btns
    return hg
end

function K.setBtn(btn, text, invert)
    btn:setText(text, btn.width)
    btn.frame.invert = invert and true or false
end

-- Build the full-screen app. o = { title, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction) }
-- layout constants are exposed via K.layout(nrows)
function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(100 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(112 * u)
    L.gap = math.floor(16 * u)
    L.side = math.floor(36 * u)
    L.bottom = math.floor(24 * u)
    local avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, avail)
    return L
end

function K.root(L, o)
    local vg = VerticalGroup:new{ align = "center" }
    -- coloured title band (Kaleido colour screen)
    vg[#vg + 1] = FrameContainer:new{
        background = Blitbuffer.ColorRGB32(128, 48, 192, 0xFF), bordersize = 0, padding = 0, margin = 0,
        width = L.W, height = L.header,
        CenterContainer:new{
            dimen = Geom:new{ w = L.W, h = L.header },
            TextWidget:new{ text = o.title, face = Font:getFace("cfont", K.fs(62)), bold = true, fgcolor = Blitbuffer.COLOR_WHITE },
        },
    }
    vg[#vg + 1] = o.status.widget
    vg[#vg + 1] = o.board
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    local root = InputContainer:new{
        name = "kt_game", kt_header = L.header,
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{
            background = WHITE, bordersize = 0, padding = 0, margin = 0,
            width = L.W, height = L.H,
            vg,
        },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = {
            KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } },
        }
        function root:onKTSwipe(_, ges)
            o.on_swipe(ges.direction)
            return true
        end
    end
    local count = 0
    -- refresh the whole app; every 12th call (or force_full) does a flashing full refresh
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui")
        end
    end
    return root
end
-- ===== end kit =====
-- ===== Kakuro logic =====
-- ENGINE START
-- grid is (n+1)x(n+1); row 0 and column 0 are clue cells; flat index = r*M + c + 1
local function buildRuns(n, white)
    local M = n + 1
    local runs, cellH, cellV = {}, {}, {}
    for r = 1, n do
        local c = 1
        while c <= n do
            if white[r * M + c + 1] == 1 then
                local s, cells = c, {}
                while c <= n and white[r * M + c + 1] == 1 do cells[#cells + 1] = r * M + c + 1; c = c + 1 end
                local run = { cells = cells, dir = "h", clue = r * M + s }
                runs[#runs + 1] = run
                for _, ci in ipairs(cells) do cellH[ci] = run end
            else c = c + 1 end
        end
    end
    for c = 1, n do
        local r = 1
        while r <= n do
            if white[r * M + c + 1] == 1 then
                local s, cells = r, {}
                while r <= n and white[r * M + c + 1] == 1 do cells[#cells + 1] = r * M + c + 1; r = r + 1 end
                local run = { cells = cells, dir = "v", clue = (s - 1) * M + c + 1 }
                runs[#runs + 1] = run
                for _, ci in ipairs(cells) do cellV[ci] = run end
            else r = r + 1 end
        end
    end
    return runs, cellH, cellV
end

-- make every white run length >= 2 and keep only the largest connected region; returns white count
local function repairLayout(n, white)
    local M = n + 1
    local changed = true
    while changed do
        changed = false
        for r = 1, n do for c = 1, n do
            local i = r * M + c + 1
            if white[i] == 1 then
                local h = (c > 1 and white[i - 1] == 1) or (c < n and white[i + 1] == 1)
                local v = (r > 1 and white[i - M] == 1) or (r < n and white[i + M] == 1)
                if not (h and v) then white[i] = 0; changed = true end
            end
        end end
        if not changed then
            local comp, best, bestn = {}, nil, 0
            for i = 1, M * M do
                if white[i] == 1 and not comp[i] then
                    local list, q, qh = {}, { i }, 1
                    comp[i] = true
                    while qh <= #q do
                        local x = q[qh]; qh = qh + 1
                        list[#list + 1] = x
                        local r, c = math.floor((x - 1) / M), (x - 1) % M
                        local nb = {}
                        if c > 1 then nb[#nb + 1] = x - 1 end
                        if c < n then nb[#nb + 1] = x + 1 end
                        if r > 1 then nb[#nb + 1] = x - M end
                        if r < n then nb[#nb + 1] = x + M end
                        for _, y in ipairs(nb) do
                            if white[y] == 1 and not comp[y] then comp[y] = true; q[#q + 1] = y end
                        end
                    end
                    if #list > bestn then best, bestn = list, #list end
                end
            end
            if best then
                local keep = {}
                for _, x in ipairs(best) do keep[x] = true end
                for i = 1, M * M do
                    if white[i] == 1 and not keep[i] then white[i] = 0; changed = true end
                end
            end
        end
    end
    local cnt = 0
    for i = 1, M * M do cnt = cnt + white[i] end
    return cnt
end

-- random black/white layout where every white run has length 2..maxRun (9 if left out) and whites
-- are connected
local function genLayout(n, maxRun)
    local M = n + 1
    local dens = (n <= 6) and 0.20 or 0.24
    maxRun = maxRun or 9
    for _ = 1, 200 do
        local white = {}
        for i = 1, M * M do white[i] = 0 end
        for r = 1, n do for c = 1, n do
            if math.random() > dens then white[r * M + c + 1] = 1 end
        end end
        local cnt = repairLayout(n, white)
        -- break runs that are too long with a black cell inside them
        for _ = 1, 30 do
            local long
            for _, r in ipairs((buildRuns(n, white))) do if #r.cells > maxRun then long = r; break end end
            if not long then break end
            white[long.cells[math.random(2, #long.cells - 1)]] = 0
            cnt = repairLayout(n, white)
        end
        local ok = cnt >= math.floor(n * n * (maxRun < 9 and 0.55 or 0.6))
        if ok then for _, r in ipairs((buildRuns(n, white))) do if #r.cells > maxRun then ok = false end end end
        if ok then return white end
    end
    return nil
end

-- fill whites with digits 1-9, no repeats in any run; returns sol (0 for black) or nil
local function fillDigits(n, white, runs, cellH, cellV)
    local M = n + 1
    local order = {}
    for i = 1, M * M do if white[i] == 1 then order[#order + 1] = i end end
    local sol = {}
    for i = 1, M * M do sol[i] = 0 end
    for _, r in ipairs(runs) do r.used = {} end
    local nodes = 0
    local function rec(k)
        if k > #order then return true end
        nodes = nodes + 1
        if nodes > 4000 then return false end
        local i = order[k]
        local hu, vu = cellH[i].used, cellV[i].used
        local digs = {}
        for d = 1, 9 do if not hu[d] and not vu[d] then digs[#digs + 1] = d end end
        for a = #digs, 2, -1 do local b = math.random(a); digs[a], digs[b] = digs[b], digs[a] end
        for _, d in ipairs(digs) do
            sol[i] = d; hu[d] = true; vu[d] = true
            if rec(k + 1) then return true end
            sol[i] = 0; hu[d] = nil; vu[d] = nil
        end
        return false
    end
    if rec(1) then
        for _, r in ipairs(runs) do
            local s = 0
            for _, ci in ipairs(r.cells) do s = s + sol[ci] end
            r.sum = s
            r.used = nil
        end
        return sol
    end
    for _, r in ipairs(runs) do r.used = nil end
    return nil
end

-- Solver for the clue puzzle, with candidate sets as 9-bit masks (digit d = bit d-1). Each run
-- keeps only the digit sets (combinations) that fit its length, its sum and its cells' candidates;
-- cells keep only digits from those sets, a digit placed in a run leaves its other cells, and a
-- digit every remaining set needs goes to the only cell that can take it. Only runs next to a
-- changed cell are looked at again. Every step only removes digits no solution can have.
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local POP, LOW, COMBOS = {}, {}, {}
for m = 0, 511 do
    local c, s, low = 0, 0, nil
    for d = 1, 9 do if band(m, lshift(1, d - 1)) ~= 0 then c = c + 1; s = s + d; low = low or d end end
    POP[m], LOW[m] = c, low
    if m > 0 then
        COMBOS[c] = COMBOS[c] or {}
        COMBOS[c][s] = COMBOS[c][s] or {}
        local t = COMBOS[c][s]
        t[#t + 1] = m
    end
end
local NOCOMBO = {}

-- a solver for one layout; it reads each run's .sum when asked, so sums may change in between.
--   S.logic() -> open cells (by index), digits left over;  nil on a contradiction
--   S.count(limit, cap, outs) -> solutions (up to limit), finished (false after cap guesses);
--   outs (optional) collects the solutions, by cell index
local function newSolver(n, white, runs)
    local M = n + 1
    local order, pos = {}, {}
    for i = 1, M * M do if white[i] == 1 then order[#order + 1] = i; pos[i] = #order end end
    local nc = #order
    local R, cellRuns = {}, {}
    for k = 1, nc do cellRuns[k] = {} end
    for ri, r in ipairs(runs) do
        local ps = {}
        for j, ci in ipairs(r.cells) do ps[j] = pos[ci] end
        R[ri] = { ps = ps, run = r, combos = NOCOMBO }
        for _, p in ipairs(ps) do local cr = cellRuns[p]; cr[#cr + 1] = ri end
    end
    local nr = #R
    local queue, inq = {}, {}
    local qh, qt = 1, 0
    local function push(ri) if not inq[ri] then inq[ri] = true; qt = qt + 1; queue[qt] = ri end end
    local function changedCell(p) local cr = cellRuns[p]; for k = 1, #cr do push(cr[k]) end end
    -- tighten one run; false on a contradiction
    local function runProp(cand, r)
        local ps = r.ps
        local A, singles, any = 0, 0, 0
        for j = 1, #ps do
            local c = cand[ps[j]]
            any = bor(any, c)
            if POP[c] == 1 then A = bor(A, c); singles = singles + 1 end
        end
        if POP[A] ~= singles then return false end -- the same digit placed twice
        local U, Req = 0, 511
        local cs = r.combos
        for k = 1, #cs do
            local C = cs[k]
            if band(C, A) == A and band(any, C) == C then
                local ok = true
                for j = 1, #ps do if band(cand[ps[j]], C) == 0 then ok = false; break end end
                if ok then U = bor(U, C); Req = band(Req, C) end
            end
        end
        if U == 0 then return false end
        local keep = band(U, bnot(A))
        for j = 1, #ps do
            local p = ps[j]
            local c = cand[p]
            if POP[c] > 1 then
                local c2 = band(c, keep)
                if c2 == 0 then return false end
                if c2 ~= c then cand[p] = c2; changedCell(p) end
            end
        end
        -- a needed digit with only one place to go
        local need = band(Req, bnot(A))
        while need ~= 0 do
            local d = band(need, -need)
            need = band(need, bnot(d))
            local where, cnt = nil, 0
            for j = 1, #ps do if band(cand[ps[j]], d) ~= 0 then where = ps[j]; cnt = cnt + 1 end end
            if cnt == 0 then return false end
            if cnt == 1 and cand[where] ~= d then cand[where] = d; changedCell(where) end
        end
        return true
    end
    local function propagate(cand)
        local ok = true
        while qh <= qt do
            local ri = queue[qh]; qh = qh + 1
            inq[ri] = nil
            if ok and not runProp(cand, R[ri]) then ok = false end
        end
        qh, qt = 1, 0
        return ok
    end
    local function start()
        for ri = 1, nr do
            local r = R[ri]
            r.combos = (COMBOS[#r.ps] or NOCOMBO)[r.run.sum] or NOCOMBO
            push(ri)
        end
        local cand = {}
        for p = 1, nc do cand[p] = 511 end
        return cand
    end
    local S = {}
    function S.logic()
        local cand = start()
        if not propagate(cand) then return nil end
        local open, left = {}, 0
        for p = 1, nc do
            local c = POP[cand[p]]
            if c > 1 then open[#open + 1] = order[p]; left = left + c - 1 end
        end
        return open, left
    end
    function S.count(limit, cap, outs)
        local count, nodes, aborted = 0, 0, false
        local function rec(cand)
            if not propagate(cand) then return end
            local best, bp = 10, nil
            for p = 1, nc do
                local c = POP[cand[p]]
                if c > 1 and c < best then best, bp = c, p; if c == 2 then break end end
            end
            if not bp then
                count = count + 1
                if outs then
                    local sl = {}
                    for p = 1, nc do sl[order[p]] = LOW[cand[p]] end
                    outs[#outs + 1] = sl
                end
                return
            end
            nodes = nodes + 1
            if nodes > cap then aborted = true return end
            local m = cand[bp]
            while m ~= 0 and not aborted and count < limit do
                local d = band(m, -m)
                m = band(m, bnot(d))
                local c2 = {}
                for p = 1, nc do c2[p] = cand[p] end
                c2[bp] = d
                changedCell(bp)
                rec(c2)
            end
        end
        rec(start())
        return count, not aborted
    end
    return S
end

-- count solutions of the clue puzzle (up to `limit`; gives up after `cap` guesses -> count, false)
local function countSolutions(n, white, runs, cellH, cellV, limit, cap, outs)
    return newSolver(n, white, runs).count(limit, cap, outs)
end

-- Generate a puzzle: returns { n, white, sol, unique }. Lays out black cells (runs of at most 6),
-- fills digits, then changes one digit at a time in cells that logic can't settle yet, keeping a
-- change when it leaves no more open digits than before (and now and then anyway, to get unstuck),
-- until logic alone solves the whole grid. Such a puzzle has exactly one solution and never needs a
-- guess. When the climb stalls, an open cell is blacked out (up to BLACKEN times), then the layout
-- is dropped for a new one. After `budget` seconds it settles for the closest fill so far
-- (unique = false); that has not happened in testing (old generator: 1.2 s, rarely unique).
local BLACKEN = 3
local MAXRUN, STEPS, PWORSE = 6, 400, 0.02
local function generatePuzzle(n, budget)
    local t0 = os.clock()
    local fallback, fbLeft = nil, math.huge
    for _ = 1, 10000 do
        local white = genLayout(n, MAXRUN)
        local runs, cellH, cellV, sol
        if white then
            runs, cellH, cellV = buildRuns(n, white)
            sol = fillDigits(n, white, runs, cellH, cellV)
        end
        local blackened = 0
        while sol do
            local S = newSolver(n, white, runs)
            local open, left = S.logic()
            for _ = 1, STEPS do
                if #open == 0 then return { n = n, white = white, sol = sol, unique = true } end
                local c = open[math.random(#open)]
                local h, v = cellH[c], cellV[c]
                local used = {}
                for _, ci in ipairs(h.cells) do used[sol[ci]] = true end
                for _, ci in ipairs(v.cells) do used[sol[ci]] = true end
                local digs = {}
                for d = 1, 9 do if not used[d] then digs[#digs + 1] = d end end
                if #digs > 0 then
                    local old, new = sol[c], digs[math.random(#digs)]
                    sol[c] = new
                    h.sum, v.sum = h.sum + new - old, v.sum + new - old
                    local o2, l2 = S.logic()
                    if o2 and (l2 <= left or math.random() < PWORSE) then
                        open, left = o2, l2
                    else
                        sol[c] = old
                        h.sum, v.sum = h.sum - new + old, v.sum - new + old
                    end
                end
            end
            if left < fbLeft then
                local wc, sc = {}, {}
                for i = 1, #white do wc[i], sc[i] = white[i], sol[i] end
                fallback, fbLeft = { n = n, white = wc, sol = sc, unique = false }, left
            end
            -- stuck: black out one of the open cells (the digits left stay a valid fill) and go on
            -- climbing, a few times, while the grid stays big enough; else take a new layout
            blackened = blackened + 1
            if blackened > BLACKEN or #open == 0 then break end
            white[open[math.random(#open)]] = 0
            if repairLayout(n, white) < math.floor(n * n * 0.5) then break end
            for i = 1, #white do if white[i] == 0 then sol[i] = 0 end end
            runs, cellH, cellV = buildRuns(n, white)
            for _, r in ipairs(runs) do
                local t = 0
                for _, ci in ipairs(r.cells) do t = t + sol[ci] end
                r.sum = t
            end
        end
        if fallback and os.clock() - t0 > budget then return fallback end
        if os.clock() - t0 > budget * 5 then return fallback end -- never spin forever (the caller says "try New")
    end
    return fallback
end
-- ENGINE END
-- ===== end logic =====
-- ===== Kakuro UI =====
local GRAY_9, GRAY_B, GRAY_D = Blitbuffer.COLOR_GRAY_9, Blitbuffer.COLOR_GRAY_B, Blitbuffer.COLOR_GRAY_D

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("kakuro")
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 36)
    local root, btn_size
    local n = 6
    local white, sol, val, runs, cellH, cellV, clueH, clueV, unique = nil, nil, nil, nil, nil, nil, nil, nil, false
    local over, sel, msg = false, nil, nil
    local hist = {}
    local solved = { [6] = 0, [8] = 0 }
    local busy = false

    local function index()
        runs, cellH, cellV = buildRuns(n, white)
        clueH, clueV = {}, {}
        for _, r in ipairs(runs) do
            local s = 0
            for _, ci in ipairs(r.cells) do s = s + sol[ci] end
            r.sum = s
            if r.dir == "h" then clueH[r.clue] = s else clueV[r.clue] = s end
        end
    end
    local function validGame(t)
        if type(t) ~= "table" or (t.n ~= 6 and t.n ~= 8) then return false end
        local m = (t.n + 1) * (t.n + 1)
        if type(t.white) ~= "table" or type(t.sol) ~= "table" or type(t.val) ~= "table" then return false end
        if #t.white ~= m or #t.sol ~= m or #t.val ~= m then return false end
        -- the stored solution must be valid: no repeated digit within a run
        local ok = pcall(function()
            local rs = buildRuns(t.n, t.white)
            for _, r in ipairs(rs) do
                local seen = {}
                for _, ci in ipairs(r.cells) do
                    local d = t.sol[ci]
                    if type(d) ~= "number" or d < 1 or d > 9 or seen[d] then error("bad") end
                    seen[d] = true
                end
            end
        end)
        return ok
    end
    if st then
        local v = st:readSetting("solved"); if type(v) == "table" then solved = { [6] = v[6] or 0, [8] = v[8] or 0 } end
        v = st:readSetting("game")
        if validGame(v) then
            n, white, sol, val = v.n, v.white, v.sol, v.val
            over, unique = v.over and true or false, v.unique and true or false
            index()
        end
    end

    local function save()
        if not st or not white then return end
        pcall(function()
            st:saveSetting("solved", solved)
            st:saveSetting("game", { n = n, white = white, sol = sol, val = val, over = over, unique = unique })
            st:flush()
        end)
    end

    local M
    local function conflicts()
        local bad = {}
        for _, r in ipairs(runs) do
            local seen, sum, full = {}, 0, true
            for _, ci in ipairs(r.cells) do
                local x = val[ci]
                if x > 0 then
                    sum = sum + x
                    if seen[x] then bad[ci] = true; bad[seen[x]] = true else seen[x] = ci end
                else full = false end
            end
            if (full and sum ~= r.sum) or sum > r.sum then
                for _, ci in ipairs(r.cells) do if val[ci] > 0 then bad[ci] = true end end
            end
        end
        return bad
    end
    local function counts()
        local f, t = 0, 0
        for i = 1, #white do if white[i] == 1 then t = t + 1; if val[i] > 0 then f = f + 1 end end end
        return f, t
    end
    local function isSolved()
        local f, t = counts()
        if f < t then return false end
        return next(conflicts()) == nil
    end

    local function statusText()
        if msg then return msg end
        if busy then return "Generating puzzle..." end
        if over then return string.format("Solved!  (%dx%d solved: %d)", n, n, solved[n]) end
        local f, t = counts()
        return string.format("%dx%d  Filled %d/%d  Solved %d", n, n, f, t, solved[n])
    end
    local function refresh(full)
        status.set(statusText())
        if btn_size then K.setBtn(btn_size, n .. "x" .. n, false) end
        root:refresh(full)
    end

    local function newGame(size)
        if busy then return end
        n = size or n
        busy, msg = true, nil
        status.set("Generating puzzle...")
        root:refresh(false)
        UIManager:scheduleIn(0.2, function()
            local ok, p = pcall(generatePuzzle, n, 1.2)
            if ok and p then
                white, sol, unique = p.white, p.sol, p.unique
                val = {}
                for i = 1, (n + 1) * (n + 1) do val[i] = 0 end
                index()
                over, sel, hist = false, nil, {}
            else
                msg = "Could not generate a puzzle - try New"
            end
            busy = false
            save()
            refresh(true)
        end)
    end

    local function setVal(i, x)
        if not i or over or not white or white[i] ~= 1 then return end
        if val[i] == x then return end
        hist[#hist + 1] = { i, val[i] }
        if #hist > 300 then table.remove(hist, 1) end
        val[i] = x
        msg = nil
        if isSolved() then
            over = true
            solved[n] = solved[n] + 1
        end
        save()
        refresh(over)
    end
    local function enter(x)
        if busy then return end
        if not sel then msg = "Tap a white cell first" refresh(false) return end
        setVal(sel, x)
    end
    local function undo()
        if busy or over then return end
        local h = table.remove(hist)
        if not h then msg = "Nothing to undo" refresh(false) return end
        val[h[1]] = h[2]
        sel, msg = h[1], nil
        save()
        refresh(false)
    end
    local function check()
        if busy or not white then return end
        if over then msg = "Already solved" refresh(false) return end
        local bad = conflicts()
        local nb = 0
        for _ in pairs(bad) do nb = nb + 1 end
        local f, t = counts()
        if nb > 0 then msg = nb .. " cells conflict (shaded)"
        elseif f < t then msg = "No conflicts so far - " .. (t - f) .. " empty"
        end
        refresh(false)
    end

    local cellsz, bsize, ox
    local function recalc()
        M = n + 1
        cellsz = math.floor(math.min(L.W - 2 * L.side, L.board) / M)
        bsize = cellsz * M
        ox = math.floor((L.W - 2 * L.side - bsize) / 2)
    end
    recalc()
    local function onTap(_, px, py)
        if busy or not white then return end
        recalc()
        local c, r = math.floor((px - ox) / cellsz), math.floor(py / cellsz)
        if px < ox or c < 0 or c >= M or r < 0 or r >= M then return end
        local i = r * M + c + 1
        if white[i] ~= 1 then return end
        sel, msg = i, nil
        refresh(false)
    end

    local function paint(self, bb, bx, by)
        recalc()
        local x0, y0 = bx + ox, by
        bb:paintRect(x0, y0, bsize, bsize, WHITE)
        if not white or busy then
            bb:paintBorder(x0, y0, bsize, bsize, 4, BLACK, 0)
            return
        end
        local bad = conflicts()
        local fs = math.floor(cellsz * 0.55)
        local cf = math.max(22, math.floor(cellsz * 0.30))
        for r = 0, M - 1 do for c = 0, M - 1 do
            local i = r * M + c + 1
            local cx, cy = x0 + c * cellsz, y0 + r * cellsz
            if white[i] == 1 then
                local KK = package.loaded["ktkit"]
                if bad[i] then if KK then KK.fill(bb, cx, cy, cellsz, cellsz, KK.C.lred) else bb:paintRect(cx, cy, cellsz, cellsz, GRAY_9) end
                elseif i == sel then if KK then KK.fill(bb, cx, cy, cellsz, cellsz, KK.C.lyellow) else bb:paintRect(cx, cy, cellsz, cellsz, GRAY_D) end end
                if val[i] > 0 then
                    K.drawText(bb, tostring(val[i]), fs, cx, cy, cellsz, cellsz, bad[i] and true or false, true)
                end
            else
                local KK = package.loaded["ktkit"]
                if KK then KK.fill(bb, cx, cy, cellsz, cellsz, KK.C.navy) else bb:paintRect(cx, cy, cellsz, cellsz, BLACK) end
                local a, d = clueH[i], clueV[i]
                if a or d then
                    K.line(bb, cx, cy, cx + cellsz, cy + cellsz, 2, WHITE)
                    if a then
                        K.drawText(bb, tostring(a), cf, cx + math.floor(cellsz * 0.45), cy + 2,
                            math.floor(cellsz * 0.55), math.floor(cellsz * 0.5), true, true)
                    end
                    if d then
                        K.drawText(bb, tostring(d), cf, cx + 2, cy + math.floor(cellsz * 0.5),
                            math.floor(cellsz * 0.55), math.floor(cellsz * 0.5), true, true)
                    end
                end
            end
        end end
        -- grid lines
        for k = 0, M do
            bb:paintRect(x0 + k * cellsz - 1, y0, 2, bsize, GRAY_9)
            bb:paintRect(x0, y0 + k * cellsz - 1, bsize, 2, GRAY_9)
        end
        bb:paintBorder(x0 - 2, y0 - 2, bsize + 4, bsize + 4, 6, BLACK, 0)
        if sel then
            local r, c = math.floor((sel - 1) / M), (sel - 1) % M
            bb:paintBorder(x0 + c * cellsz + 3, y0 + r * cellsz + 3, cellsz - 6, cellsz - 6, 5, BLACK, 0)
        end
    end

    local board = K.board(L.W - 2 * L.side, L.board, paint, onTap)
    local numSpecs = {}
    for d = 1, 9 do numSpecs[d] = { text = tostring(d), callback = function() enter(d) end } end
    numSpecs[10] = { text = "Clr", callback = function() if sel then setVal(sel, 0) end end }
    local numRow = K.row(numSpecs, L.W - 2 * L.side, L.btn, 10, 36)
    local actRow = K.row({
        { text = "New", callback = function() newGame(n) end },
        { text = n .. "x" .. n, callback = function() newGame(n == 6 and 8 or 6) end },
        { text = "Undo", callback = undo },
        { text = "Check", callback = check },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)
    btn_size = actRow.buttons[2]

    root = K.root(L, { title = "Kakuro", status = status, board = board, rows = { numRow, actRow }, on_close = on_close })
    UIManager:show(root)
    if not white then
        newGame(n)
    else
        refresh(true)
    end
end

return __kt_app
