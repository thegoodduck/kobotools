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
            background = Blitbuffer.ColorRGB32(255, 221, 238, 0xFF),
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
        background = Blitbuffer.ColorRGB32(208, 48, 128, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Sudoku =====
-- ENGINE START
local bit = require("bit")
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local POP = {}
for m = 0, 511 do
    local c, x = 0, m
    while x > 0 do c = c + (x % 2); x = (x - x % 2) / 2 end
    POP[m] = c
end
local DIGIT = {} -- single-bit mask -> digit
for d = 1, 9 do DIGIT[lshift(1, d - 1)] = d end
local R, C, B = {}, {}, {}
for i = 1, 81 do
    R[i] = math.floor((i - 1) / 9) + 1
    C[i] = (i - 1) % 9 + 1
    B[i] = math.floor((R[i] - 1) / 3) * 3 + math.floor((C[i] - 1) / 3) + 1
end
local UNITS = {}
for u = 1, 9 do
    UNITS[u], UNITS[9 + u], UNITS[18 + u] = {}, {}, {}
end
for i = 1, 81 do
    table.insert(UNITS[R[i]], i)
    table.insert(UNITS[9 + C[i]], i)
    table.insert(UNITS[18 + B[i]], i)
end
local PEERS = {}
for i = 1, 81 do
    local t, seen = {}, { [i] = true }
    for j = 1, 81 do
        if not seen[j] and (R[j] == R[i] or C[j] == C[i] or B[j] == B[i]) then t[#t + 1] = j end
    end
    PEERS[i] = t
end

-- count solutions (up to limit). If want_first is a table it receives the first solution.
local function countSolutions(grid, limit, want_first, rnd)
    local g, rm, cm, bm = {}, {}, {}, {}
    for k = 1, 9 do rm[k], cm[k], bm[k] = 0, 0, 0 end
    for i = 1, 81 do
        g[i] = grid[i]
        if g[i] > 0 then
            local b = lshift(1, g[i] - 1)
            rm[R[i]] = bor(rm[R[i]], b); cm[C[i]] = bor(cm[C[i]], b); bm[B[i]] = bor(bm[B[i]], b)
        end
    end
    local n = 0
    local order = { 1, 2, 3, 4, 5, 6, 7, 8, 9 }
    local function rec()
        local bi, bc, bmask = nil, 10, 0
        for i = 1, 81 do
            if g[i] == 0 then
                local m = band(bnot(bor(rm[R[i]], cm[C[i]], bm[B[i]])), 511)
                local c = POP[m]
                if c < bc then
                    bc, bi, bmask = c, i, m
                    if c <= 1 then break end
                end
            end
        end
        if not bi then
            n = n + 1
            if want_first and n == 1 then for i = 1, 81 do want_first[i] = g[i] end end
            return n >= limit
        end
        if bc == 0 then return false end
        local r, c, b = R[bi], C[bi], B[bi]
        local ord = order
        if rnd then
            ord = { 1, 2, 3, 4, 5, 6, 7, 8, 9 }
            for k = 9, 2, -1 do local j = math.random(k); ord[k], ord[j] = ord[j], ord[k] end
        end
        for k = 1, 9 do
            local d = ord[k]
            local bt = lshift(1, d - 1)
            if band(bmask, bt) ~= 0 then
                g[bi] = d
                rm[r] = bor(rm[r], bt); cm[c] = bor(cm[c], bt); bm[b] = bor(bm[b], bt)
                local stop = rec()
                g[bi] = 0
                rm[r] = band(rm[r], bnot(bt)); cm[c] = band(cm[c], bnot(bt)); bm[b] = band(bm[b], bnot(bt))
                if stop then return true end
            end
        end
        return false
    end
    rec()
    return n
end

-- human-style solver. maxtech: 1 naked singles, 2 + hidden singles, 3 + pairs/pointing/claiming
-- returns solved(bool), hardest technique used
local function logicSolve(puz, maxtech)
    local g, cand = {}, {}
    for i = 1, 81 do g[i] = puz[i] end
    for i = 1, 81 do
        if g[i] == 0 then
            local m = 511
            for _, j in ipairs(PEERS[i]) do
                if g[j] > 0 then m = band(m, bnot(lshift(1, g[j] - 1))) end
            end
            cand[i] = m
        else cand[i] = 0 end
    end
    local function place(i, d)
        g[i] = d; cand[i] = 0
        local nb = bnot(lshift(1, d - 1))
        for _, j in ipairs(PEERS[i]) do if g[j] == 0 then cand[j] = band(cand[j], nb) end end
    end
    local used = 1
    while true do
        local progress = false
        for i = 1, 81 do
            if g[i] == 0 then
                local m = cand[i]
                if m == 0 then return false, used end
                if POP[m] == 1 then place(i, DIGIT[m]); progress = true end
            end
        end
        if not progress and maxtech >= 2 then
            for u = 1, 27 do
                local cells = UNITS[u]
                for d = 1, 9 do
                    local bt = lshift(1, d - 1)
                    local cnt, at, has = 0, nil, false
                    for k = 1, 9 do
                        local i = cells[k]
                        if g[i] == d then has = true; break end
                        if g[i] == 0 and band(cand[i], bt) ~= 0 then cnt = cnt + 1; at = i end
                    end
                    if not has and cnt == 1 then place(at, d); progress = true; if used < 2 then used = 2 end end
                end
            end
        end
        if not progress and maxtech >= 3 then
            -- naked pairs
            for u = 1, 27 do
                local cells = UNITS[u]
                for a = 1, 8 do
                    local ia = cells[a]
                    if g[ia] == 0 and POP[cand[ia]] == 2 then
                        for b = a + 1, 9 do
                            local ib = cells[b]
                            if g[ib] == 0 and cand[ib] == cand[ia] then
                                for k = 1, 9 do
                                    local ic = cells[k]
                                    if ic ~= ia and ic ~= ib and g[ic] == 0 and band(cand[ic], cand[ia]) ~= 0 then
                                        cand[ic] = band(cand[ic], bnot(cand[ia])); progress = true
                                    end
                                end
                            end
                        end
                    end
                end
            end
            -- pointing / claiming: box <-> line
            for bx = 1, 9 do
                for d = 1, 9 do
                    local bt = lshift(1, d - 1)
                    local rows, cols, n = {}, {}, 0
                    for _, i in ipairs(UNITS[18 + bx]) do
                        if g[i] == 0 and band(cand[i], bt) ~= 0 then rows[R[i]] = true; cols[C[i]] = true; n = n + 1 end
                    end
                    if n > 0 then
                        local nr, nc, rr, cc = 0, 0, nil, nil
                        for k in pairs(rows) do nr = nr + 1; rr = k end
                        for k in pairs(cols) do nc = nc + 1; cc = k end
                        if nr == 1 then
                            for _, i in ipairs(UNITS[rr]) do
                                if B[i] ~= bx and g[i] == 0 and band(cand[i], bt) ~= 0 then cand[i] = band(cand[i], bnot(bt)); progress = true end
                            end
                        end
                        if nc == 1 then
                            for _, i in ipairs(UNITS[9 + cc]) do
                                if B[i] ~= bx and g[i] == 0 and band(cand[i], bt) ~= 0 then cand[i] = band(cand[i], bnot(bt)); progress = true end
                            end
                        end
                    end
                end
            end
            for u = 1, 18 do
                for d = 1, 9 do
                    local bt = lshift(1, d - 1)
                    local boxes, n, bb = {}, 0, nil
                    for _, i in ipairs(UNITS[u]) do
                        if g[i] == 0 and band(cand[i], bt) ~= 0 then boxes[B[i]] = true; n = n + 1 end
                    end
                    local nbx = 0
                    for k in pairs(boxes) do nbx = nbx + 1; bb = k end
                    if n > 0 and nbx == 1 then
                        for _, i in ipairs(UNITS[18 + bb]) do
                            local inline = (u <= 9) and (R[i] == u) or (u > 9 and C[i] == u - 9)
                            if not inline and g[i] == 0 and band(cand[i], bt) ~= 0 then cand[i] = band(cand[i], bnot(bt)); progress = true end
                        end
                    end
                end
            end
            if progress and used < 3 then used = 3 end
        end
        if not progress then break end
    end
    for i = 1, 81 do if g[i] == 0 then return false, used end end
    return true, used
end

local SUDOKU_LEVELS = {
    { name = "Easy", lo = 38, hi = 42 },
    { name = "Medium", lo = 31, hi = 35 },
    { name = "Hard", lo = 24, hi = 28 },
}

local function meets(puz, level)
    if level == 1 then return (logicSolve(puz, 1))
    elseif level == 2 then
        local s1 = logicSolve(puz, 1)
        return (not s1) and (logicSolve(puz, 2)) or false
    else
        if logicSolve(puz, 2) then return false end
        return (logicSolve(puz, 3))
    end
end

-- generate puzzle: returns puzzle(81), solution(81), achieved(bool)
local function generate(level, budget)
    local clock = os.clock
    local deadline = clock() + budget
    local lv = SUDOKU_LEVELS[level]
    local fallback_p, fallback_s
    local attempts = 0
    while true do
        attempts = attempts + 1
        local empty = {}
        for i = 1, 81 do empty[i] = 0 end
        local sol = {}
        countSolutions(empty, 1, sol, true)
        local puz = {}
        for i = 1, 81 do puz[i] = sol[i] end
        local target = math.random(lv.lo, lv.hi)
        local clues = 81
        local order = {}
        for i = 1, 81 do order[i] = i end
        for k = 81, 2, -1 do local j = math.random(k); order[k], order[j] = order[j], order[k] end
        for _, i in ipairs(order) do
            if clues <= target then break end
            local keep = puz[i]
            puz[i] = 0
            if countSolutions(puz, 2) ~= 1 then puz[i] = keep else clues = clues - 1 end
        end
        if not fallback_p then fallback_p, fallback_s = puz, sol end
        if meets(puz, level) then return puz, sol, true, attempts end
        if clock() > deadline then break end
    end
    return fallback_p, fallback_s, false, attempts
end
-- ENGINE END

local function fmtTime(s)
    s = math.floor(s)
    if s >= 3600 then return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60) end
    return string.format("%02d:%02d", math.floor(s / 60), s % 60)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sudoku = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("sudoku")
    local level = 2
    local bests = {}
    local puz, sol, val, pm, hinted, wrong
    local elapsed, hints, over, pencil, sel, msg = 0, 0, false, false, nil, nil
    local t_start = os.time()
    if st then
        local v = st:readSetting("level"); if SUDOKU_LEVELS[v or 0] then level = v end
        v = st:readSetting("bests"); if type(v) == "table" then bests = v end
        v = st:readSetting("game")
        if type(v) == "table" and v.puz and #v.puz == 81 and #v.sol == 81 and #v.val == 81 then
            puz, sol, val, pm = v.puz, v.sol, v.val, v.pm or {}
            hinted = v.hinted or {}
            elapsed, hints, over = v.elapsed or 0, v.hints or 0, v.over or false
            pencil = v.pencil or false
            for i = 1, 81 do pm[i] = pm[i] or 0; hinted[i] = hinted[i] or 0 end
        end
    end
    local function getElapsed()
        if over then return elapsed end
        return elapsed + (os.time() - t_start)
    end
    local function save()
        if not st then return end
        elapsed = getElapsed(); t_start = os.time()
        pcall(function()
            st:saveSetting("level", level)
            st:saveSetting("bests", bests)
            st:saveSetting("game", {
                puz = puz, sol = sol, val = val, pm = pm, hinted = hinted,
                elapsed = elapsed, hints = hints, over = over, pencil = pencil,
            })
            st:flush()
        end)
    end

    local L = K.layout(3)
    local status = K.status(L.W, L.status, 38)
    local root, btn_pencil, btn_level
    local tick

    local function updateStatus()
        local t = SUDOKU_LEVELS[level].name .. "   " .. fmtTime(getElapsed())
        if hints > 0 then t = t .. "   Hints " .. hints end
        if over then t = "Solved!  " .. fmtTime(elapsed) .. (bests[level] and ("   Best " .. fmtTime(bests[level])) or "") end
        if msg then t = msg .. "   |   " .. fmtTime(getElapsed()) end
        status.set(t)
    end

    local function setupGame(p, s)
        puz, sol = p, s
        val, pm, hinted, wrong = {}, {}, {}, {}
        for i = 1, 81 do val[i] = p[i]; pm[i] = 0; hinted[i] = 0 end
        elapsed, hints, over, sel, msg = 0, 0, false, nil, nil
        t_start = os.time()
        save()
        updateStatus()
    end

    local function newGame(lv)
        level = lv or level
        status.set("Generating " .. SUDOKU_LEVELS[level].name .. " puzzle...")
        root:refresh()
        UIManager:scheduleIn(0.15, function()
            local p, s = generate(level, 1.0)
            setupGame(p, s)
            root:refresh(true)
        end)
    end

    wrong = {}
    if not puz then
        local p, s = generate(level, 1.0)
        setupGame(p, s)
    else
        updateStatus()
    end

    local function isGiven(i) return puz[i] > 0 end

    local function removeFromPeers(i, d)
        local nb = bnot(lshift(1, d - 1))
        for _, j in ipairs(PEERS[i]) do pm[j] = band(pm[j], nb) end
    end

    local function checkWin()
        for i = 1, 81 do if val[i] ~= sol[i] then return false end end
        over = true
        elapsed = getElapsed()
        local b = bests[level]
        if not b or elapsed < b then bests[level] = elapsed end
        return true
    end

    local enter, erase, hint
    enter = function(d)
        msg = nil
        if over then return end
        if not sel then msg = "Select a cell first"; updateStatus(); root:refresh(); return end
        if isGiven(sel) or hinted[sel] == 1 then msg = "That cell is fixed"; updateStatus(); root:refresh(); return end
        wrong = {}
        if pencil then
            if val[sel] == 0 then pm[sel] = bit.bxor(pm[sel], lshift(1, d - 1)) end
        else
            if val[sel] == d then val[sel] = 0
            else
                val[sel] = d; pm[sel] = 0
                removeFromPeers(sel, d)
            end
            checkWin()
        end
        save(); updateStatus(); root:refresh(over)
    end

    erase = function()
        msg = nil
        if over or not sel or isGiven(sel) or hinted[sel] == 1 then return end
        val[sel], pm[sel] = 0, 0
        wrong = {}
        save(); updateStatus(); root:refresh()
    end

    local function check()
        if over then return end
        wrong = {}
        local n = 0
        for i = 1, 81 do
            if val[i] > 0 and val[i] ~= sol[i] then wrong[i] = true; n = n + 1 end
        end
        msg = (n == 0) and "No mistakes so far" or (n .. (n == 1 and " cell is wrong" or " cells are wrong"))
        updateStatus(); root:refresh()
    end

    hint = function()
        if over then return end
        local i = sel
        if not i or isGiven(i) or val[i] == sol[i] then
            local c = {}
            for k = 1, 81 do if not isGiven(k) and val[k] ~= sol[k] then c[#c + 1] = k end end
            if #c == 0 then return end
            i = c[math.random(#c)]
        end
        val[i], pm[i], hinted[i] = sol[i], 0, 1
        removeFromPeers(i, sol[i])
        hints = hints + 1
        sel = i
        wrong = {}
        msg = nil
        checkWin()
        save(); updateStatus(); root:refresh(over)
    end

    -- undo: digits, pencil marks and hints (the hint counter stays honest)
    local U = require("ktkit").undo(function() return { val, pm, hinted } end)
    enter, erase, hint = U.wrap(enter), U.wrap(erase), U.wrap(hint)
    local function undo()
        if over then return end
        if U.pop() then wrong = {}; msg = nil; save() else msg = "Nothing to undo" end
        updateStatus(); root:refresh()
    end

    local cell = math.floor(L.board / 9)
    local gw = cell * 9
    local ox = math.floor((L.board - gw) / 2)

    local function paint(self, bb, x, y)
        local gx, gy = x + ox, y
        local selv = sel and val[sel] or 0
        -- conflicts
        local conflict = {}
        for i = 1, 81 do
            local v = val[i]
            if v > 0 then
                for _, j in ipairs(PEERS[i]) do
                    if val[j] == v then conflict[i] = true; break end
                end
            end
        end
        for i = 1, 81 do
            local px, py = gx + (C[i] - 1) * cell, gy + (R[i] - 1) * cell
            local v = val[i]
            local bg = WHITE
            if isGiven(i) then bg = Blitbuffer.COLOR_GRAY_E end
            if selv > 0 and v == selv then bg = Blitbuffer.COLOR_GRAY_B end
            local bad = conflict[i] or wrong[i]
            local KK = package.loaded["ktkit"]
            if KK and not bad then
                if selv > 0 and v == selv then bg = KK.C.lyellow elseif isGiven(i) then bg = KK.C.lblue end
            end
            if bad then bg = BLACK end
            if KK then KK.fill(bb, px, py, cell, cell, bg) else bb:paintRect(px, py, cell, cell, bg) end
            if v > 0 then
                K.drawText(bb, tostring(v), math.floor(cell * 0.6), px, py, cell, cell, bad, isGiven(i))
                if hinted[i] == 1 and not bad then
                    bb:paintRect(px + cell - 20, py + 6, 12, 12, BLACK)
                end
            elseif pm[i] ~= 0 then
                local sub = math.floor(cell / 3)
                for d = 1, 9 do
                    if band(pm[i], lshift(1, d - 1)) ~= 0 then
                        local sx = px + ((d - 1) % 3) * sub
                        local sy = py + math.floor((d - 1) / 3) * sub
                        K.drawText(bb, tostring(d), math.floor(cell * 0.29), sx, sy, sub, sub, false, true)
                    end
                end
            end
        end
        -- grid lines
        for k = 0, 9 do
            local t = (k % 3 == 0) and 6 or 2
            local col = (k % 3 == 0) and BLACK or Blitbuffer.COLOR_GRAY_5
            bb:paintRect(gx + k * cell - math.floor(t / 2), gy - math.floor(t / 2), t, gw + t, col)
            bb:paintRect(gx - math.floor(t / 2), gy + k * cell - math.floor(t / 2), gw + t, t, col)
        end
        if sel then
            local px, py = gx + (C[sel] - 1) * cell, gy + (R[sel] - 1) * cell
            bb:paintBorder(px, py, cell, cell, 8, BLACK)
            bb:paintBorder(px + 8, py + 8, cell - 16, cell - 16, 2, WHITE)
        end
    end

    local function onTap(_, bx, by)
        local c = math.floor((bx - ox) / cell) + 1
        local r = math.floor(by / cell) + 1
        if bx < ox or c < 1 or c > 9 or r < 1 or r > 9 then return end
        local i = (r - 1) * 9 + c
        sel = (sel ~= i) and i or nil
        msg = nil
        updateStatus()
        root:refresh()
    end

    local board = K.board(L.board, L.board, paint, onTap)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local pad = {}
    for d = 1, 9 do pad[d] = { text = tostring(d), callback = function() enter(d) end } end
    local rowPad = K.row(pad, L.W - 2 * L.side, L.btn, math.floor(8 * L.u), 46)
    local function pencilText() return pencil and "Pencil: ON" or "Pencil" end
    local row2 = K.row({
        { text = pencilText(), callback = function()
            pencil = not pencil
            K.setBtn(btn_pencil, pencilText(), pencil)
            msg = nil
            save(); updateStatus(); root:refresh()
        end },
        { text = "Erase", callback = function() erase() end },
        { text = "Check", callback = check },
        { text = "Hint", callback = function() hint() end },
        { text = "↶ Undo", callback = undo },
    }, L.W - 2 * L.side, L.btn, L.gap, 30)
    btn_pencil = row2.buttons[1]
    K.setBtn(btn_pencil, pencilText(), pencil)
    local function levelText() return "Level: " .. SUDOKU_LEVELS[level].name end
    local row3 = K.row({
        { text = levelText(), callback = function()
            level = level % #SUDOKU_LEVELS + 1
            K.setBtn(btn_level, levelText())
            msg = "New game will be " .. SUDOKU_LEVELS[level].name
            updateStatus(); root:refresh()
        end },
        { text = "New Game", callback = function() newGame() end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 30)
    btn_level = row3.buttons[1]

    root = K.root(L, {
        title = "Sudoku", status = status, board = board,
        rows = { indent(rowPad), indent(row2), indent(row3) }, on_close = on_close,
    })
    local base_exit = root.exit
    function root:exit()
        UIManager:unschedule(tick)
        save()
        base_exit(self)
    end
    tick = function()
        if over or not root then return end
        updateStatus()
        UIManager:setDirty(root, "ui", Geom:new{ x = 0, y = L.header, w = L.W, h = L.status })
        UIManager:scheduleIn(30, tick)
    end
    UIManager:show(root)
    root:refresh(true)
    UIManager:scheduleIn(30, tick)
end

return WidgetContainer:extend{ name = "kt_sudoku", is_doc_only = false }
