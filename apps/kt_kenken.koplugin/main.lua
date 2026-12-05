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

-- ===== KenKen =====
local GRAY_9, GRAY_B, GRAY_D = Blitbuffer.COLOR_GRAY_9, Blitbuffer.COLOR_GRAY_B, Blitbuffer.COLOR_GRAY_D
local RED = Blitbuffer.ColorRGB32(190, 0, 0, 255)

-- random Latin square by randomized backtracking
local function latinSquare(n)
    local g = {}
    for i = 1, n * n do g[i] = 0 end
    local rowm, colm = {}, {}
    for i = 1, n do rowm[i], colm[i] = {}, {} end
    local function fill(pos)
        if pos > n * n then return true end
        local r, c = math.floor((pos - 1) / n) + 1, (pos - 1) % n + 1
        local vals = {}
        for v = 1, n do if not rowm[r][v] and not colm[c][v] then vals[#vals + 1] = v end end
        for i = #vals, 2, -1 do local j = math.random(i); vals[i], vals[j] = vals[j], vals[i] end
        for _, v in ipairs(vals) do
            g[pos] = v; rowm[r][v] = true; colm[c][v] = true
            if fill(pos + 1) then return true end
            g[pos] = 0; rowm[r][v] = nil; colm[c][v] = nil
        end
        return false
    end
    fill(1)
    return g
end

-- cages: list of { cells = {idx...}, op = "+-x/=", target = n }
local function makeCages(n, sol)
    local owner = {}
    local cages = {}
    local order = {}
    for i = 1, n * n do order[i] = i end
    for i = #order, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
    local maxsz = (n == 4) and 3 or 4
    local function pickSize()
        local r = math.random(100)
        if r <= 12 then return 1 end
        if r <= 55 then return 2 end
        if r <= 88 then return math.min(3, maxsz) end
        return maxsz
    end
    for _, start in ipairs(order) do
        if not owner[start] then
            local cage = { cells = { start } }
            owner[start] = cage
            local want = pickSize()
            while #cage.cells < want do
                local opts = {}
                for _, ci in ipairs(cage.cells) do
                    local r, c = math.floor((ci - 1) / n) + 1, (ci - 1) % n + 1
                    local nb = {}
                    if r > 1 then nb[#nb + 1] = ci - n end
                    if r < n then nb[#nb + 1] = ci + n end
                    if c > 1 then nb[#nb + 1] = ci - 1 end
                    if c < n then nb[#nb + 1] = ci + 1 end
                    for _, x in ipairs(nb) do if not owner[x] then opts[#opts + 1] = x end end
                end
                if #opts == 0 then break end
                local pick = opts[math.random(#opts)]
                owner[pick] = cage
                cage.cells[#cage.cells + 1] = pick
            end
            table.sort(cage.cells)
            cages[#cages + 1] = cage
        end
    end
    for _, cage in ipairs(cages) do
        local vals = {}
        for _, ci in ipairs(cage.cells) do vals[#vals + 1] = sol[ci] end
        if #vals == 1 then
            cage.op, cage.target = "=", vals[1]
        elseif #vals == 2 then
            local a, b = math.max(vals[1], vals[2]), math.min(vals[1], vals[2])
            local ops = { "+", "-", "x" }
            if a % b == 0 then ops[#ops + 1] = "/" end
            cage.op = ops[math.random(#ops)]
            if cage.op == "+" then cage.target = a + b
            elseif cage.op == "-" then cage.target = a - b
            elseif cage.op == "x" then cage.target = a * b
            else cage.target = math.floor(a / b) end
        else
            local sum, prod = 0, 1
            for _, v in ipairs(vals) do sum, prod = sum + v, prod * v end
            if math.random(2) == 1 then cage.op, cage.target = "+", sum
            else cage.op, cage.target = "x", prod end
        end
    end
    return cages
end

-- does a full set of values satisfy the cage?
local function cageOk(cage, v)
    local op, t = cage.op, cage.target
    if op == "=" then return v[cage.cells[1]] == t end
    if op == "+" then
        local s = 0
        for _, ci in ipairs(cage.cells) do s = s + v[ci] end
        return s == t
    elseif op == "x" then
        local p = 1
        for _, ci in ipairs(cage.cells) do p = p * v[ci] end
        return p == t
    else
        local a, b = v[cage.cells[1]], v[cage.cells[2]]
        local hi, lo = math.max(a, b), math.min(a, b)
        if op == "-" then return hi - lo == t end
        return lo > 0 and hi % lo == 0 and math.floor(hi / lo) == t
    end
end

-- count solutions (stops at `limit` or after `cap` nodes; returns count, exhausted)
local function countSolutions(n, cages, limit, cap)
    local owner = {}
    for _, cg in ipairs(cages) do for _, ci in ipairs(cg.cells) do owner[ci] = cg end end
    local v = {}
    for i = 1, n * n do v[i] = 0 end
    local rowm, colm = {}, {}
    for i = 1, n do rowm[i], colm[i] = {}, {} end
    local count, nodes, aborted = 0, 0, false
    local function partialOk(cg)
        local filled, sum, prod = 0, 0, 1
        for _, ci in ipairs(cg.cells) do
            if v[ci] > 0 then filled = filled + 1; sum = sum + v[ci]; prod = prod * v[ci] end
        end
        if filled == #cg.cells then return cageOk(cg, v) end
        if cg.op == "+" then return sum < cg.target
        elseif cg.op == "x" then return cg.target % prod == 0 end
        return true
    end
    local function rec(pos)
        if aborted or count >= limit then return end
        if pos > n * n then count = count + 1 return end
        nodes = nodes + 1
        if nodes > cap then aborted = true return end
        local r, c = math.floor((pos - 1) / n) + 1, (pos - 1) % n + 1
        for d = 1, n do
            if not rowm[r][d] and not colm[c][d] then
                v[pos] = d; rowm[r][d] = true; colm[c][d] = true
                if partialOk(owner[pos]) then rec(pos + 1) end
                v[pos] = 0; rowm[r][d] = nil; colm[c][d] = nil
                if aborted or count >= limit then return end
            end
        end
    end
    rec(1)
    return count, not aborted
end

local function generate(n)
    local best
    for _ = 1, 40 do
        local sol = latinSquare(n)
        local cages = makeCages(n, sol)
        local cnt, done = countSolutions(n, cages, 2, 60000)
        best = { sol = sol, cages = cages }
        if cnt == 1 and done then return best, true end
    end
    return best, false
end

local function cageLabel(cg)
    if cg.op == "=" then return tostring(cg.target) end
    local o = cg.op
    if o == "x" then o = "\195\151" elseif o == "/" then o = "\195\183" end
    return cg.target .. o
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.kenken = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("kenken")
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 36)
    local root, btn_size, nbtns
    local n = 4
    local cages, sol, val, owner = nil, nil, nil, nil
    local over, sel, msg = false, nil, nil
    local hist = {}
    local solved = { [4] = 0, [6] = 0 }
    local busy = false

    local function indexCages()
        owner = {}
        for _, cg in ipairs(cages) do for _, ci in ipairs(cg.cells) do owner[ci] = cg end end
    end
    local function validGame(t)
        if type(t) ~= "table" or (t.n ~= 4 and t.n ~= 6) then return false end
        local nn = t.n * t.n
        if type(t.val) ~= "table" or type(t.sol) ~= "table" or type(t.cages) ~= "table" then return false end
        if #t.val ~= nn or #t.sol ~= nn then return false end
        local seen = 0
        for _, cg in ipairs(t.cages) do
            if type(cg.cells) ~= "table" or not cg.op or not cg.target then return false end
            seen = seen + #cg.cells
        end
        return seen == nn
    end
    if st then
        local v = st:readSetting("solved"); if type(v) == "table" then solved = { [4] = v[4] or 0, [6] = v[6] or 0 } end
        v = st:readSetting("game")
        if validGame(v) then
            n, cages, sol, val = v.n, v.cages, v.sol, v.val
            over = v.over and true or false
            indexCages()
        end
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("solved", solved)
            st:saveSetting("game", { n = n, cages = cages, sol = sol, val = val, over = over })
            st:flush()
        end)
    end

    -- conflicts: cells with duplicate in row/col, or cages that are full but wrong
    local function conflicts()
        local bad = {}
        for r = 1, n do
            local seen = {}
            for c = 1, n do
                local i = (r - 1) * n + c
                local x = val[i]
                if x > 0 then
                    if seen[x] then bad[i] = true; bad[seen[x]] = true else seen[x] = i end
                end
            end
        end
        for c = 1, n do
            local seen = {}
            for r = 1, n do
                local i = (r - 1) * n + c
                local x = val[i]
                if x > 0 then
                    if seen[x] then bad[i] = true; bad[seen[x]] = true else seen[x] = i end
                end
            end
        end
        for _, cg in ipairs(cages) do
            local full = true
            for _, ci in ipairs(cg.cells) do if val[ci] == 0 then full = false break end end
            if full and not cageOk(cg, val) then
                for _, ci in ipairs(cg.cells) do bad[ci] = true end
            end
        end
        return bad
    end
    local function filledCount()
        local f = 0
        for i = 1, n * n do if val[i] > 0 then f = f + 1 end end
        return f
    end
    local function isSolved()
        if filledCount() < n * n then return false end
        return next(conflicts()) == nil
    end

    local function statusText()
        if msg then return msg end
        if over then return string.format("Solved!  (%dx%d solved: %d)", n, n, solved[n]) end
        if busy then return "Generating puzzle..." end
        return string.format("%dx%d  Filled %d/%d  Solved %d", n, n, filledCount(), n * n, solved[n])
    end
    local function refresh(full)
        status.set(statusText())
        if btn_size then K.setBtn(btn_size, n .. "x" .. n, false) end
        if nbtns then for d = 5, 6 do K.setBtn(nbtns[d], n >= d and tostring(d) or " ", false) end end
        root:refresh(full)
    end

    local function newGame(size)
        if busy then return end
        n = size or n
        busy, msg = true, nil
        status.set("Generating puzzle...")
        root:refresh(false)
        UIManager:scheduleIn(0.2, function()
            local p = generate(n)
            cages, sol = p.cages, p.sol
            indexCages()
            val = {}
            for i = 1, n * n do val[i] = 0 end
            over, sel, hist, busy = false, nil, {}, false
            save()
            refresh(true)
        end)
    end

    local function setVal(i, x)
        if not i or over then return end
        if val[i] == x then return end
        hist[#hist + 1] = { i, val[i] }
        if #hist > 200 then table.remove(hist, 1) end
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
        if not sel then msg = "Tap a cell first" refresh(false) return end
        if x > n then return end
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
        if busy then return end
        if over then msg = "Already solved" refresh(false) return end
        local bad = conflicts()
        local nb = 0
        for _ in pairs(bad) do nb = nb + 1 end
        if nb > 0 then msg = nb .. " cells conflict (shaded)"
        elseif filledCount() < n * n then msg = "No conflicts so far - " .. (n * n - filledCount()) .. " empty"
        end
        refresh(false)
    end
    local function toggleSize()
        newGame(n == 4 and 6 or 4)
    end

    local cellsz, bsize, ox
    local function recalc()
        cellsz = math.floor(L.board / n)
        bsize = cellsz * n
        ox = math.floor((L.board - bsize) / 2)
    end
    recalc()
    local function onTap(_, px, py)
        if busy then return end
        recalc()
        local x, y = math.floor((px - ox) / cellsz) + 1, math.floor(py / cellsz) + 1
        if px < ox or x < 1 or x > n or y < 1 or y > n then return end
        sel = (y - 1) * n + x
        msg = nil
        refresh(false)
    end

    local function paint(self, bb, bx, by)
        recalc()
        local x0, y0 = bx + ox, by
        bb:paintRect(x0, y0, bsize, bsize, WHITE)
        if not cages or busy then
            bb:paintBorder(x0, y0, bsize, bsize, 4, BLACK, 0)
            return
        end
        local bad = conflicts()
        local fs = math.floor(cellsz * 0.50)
        local lbl = math.max(24, math.floor(cellsz * 0.21))
        for i = 1, n * n do
            local r, c = math.floor((i - 1) / n), (i - 1) % n
            local cx, cy = x0 + c * cellsz, y0 + r * cellsz
            local isbad = bad[i]
            local KK = package.loaded["ktkit"]
            if isbad then
                if KK then KK.fill(bb, cx, cy, cellsz, cellsz, KK.C.lred) else bb:paintRect(cx, cy, cellsz, cellsz, GRAY_9) end
            elseif i == sel then
                if KK then KK.fill(bb, cx, cy, cellsz, cellsz, KK.C.lyellow) else bb:paintRect(cx, cy, cellsz, cellsz, GRAY_D) end
            end
            if val[i] > 0 then
                K.drawText(bb, tostring(val[i]), fs, cx, cy + math.floor(cellsz * 0.10), cellsz, cellsz, isbad, true)
            end
        end
        -- cage labels at the top-left cell of each cage
        for _, cg in ipairs(cages) do
            local ci = cg.cells[1]
            local r, c = math.floor((ci - 1) / n), (ci - 1) % n
            local cx, cy = x0 + c * cellsz, y0 + r * cellsz
            local t = K.text(cageLabel(cg), lbl, bad[ci] and true or false, true)
            t:paintTo(bb, cx + 6, cy + 2)
        end
        -- grid: thin inside cages, thick between cages
        local thin, thick = 1, math.max(5, math.floor(cellsz * 0.04))
        for r = 0, n - 1 do for c = 0, n - 1 do
            local i = r * n + c + 1
            local cx, cy = x0 + c * cellsz, y0 + r * cellsz
            -- right edge
            if c < n - 1 then
                local t = (owner[i] ~= owner[i + 1]) and thick or thin
                bb:paintRect(cx + cellsz - math.floor(t / 2), cy, t, cellsz, BLACK)
            end
            if r < n - 1 then
                local t = (owner[i] ~= owner[i + n]) and thick or thin
                bb:paintRect(cx, cy + cellsz - math.floor(t / 2), cellsz, t, BLACK)
            end
        end end
        bb:paintBorder(x0 - 2, y0 - 2, bsize + 4, bsize + 4, 6, BLACK, 0)
        if sel then
            local r, c = math.floor((sel - 1) / n), (sel - 1) % n
            bb:paintBorder(x0 + c * cellsz + 3, y0 + r * cellsz + 3, cellsz - 6, cellsz - 6, 5, BLACK, 0)
        end
    end

    local board = K.board(L.board, L.board, paint, onTap)
    local numSpecs = {}
    for d = 1, 6 do numSpecs[d] = { text = tostring(d), callback = function() enter(d) end } end
    numSpecs[7] = { text = "Clr", callback = function() if sel then setVal(sel, 0) end end }
    local numRow = K.row(numSpecs, L.W - 2 * L.side, L.btn, L.gap, 40)
    local actRow = K.row({
        { text = "New", callback = function() newGame(n) end },
        { text = n .. "x" .. n, callback = toggleSize },
        { text = "Undo", callback = undo },
        { text = "Check", callback = check },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)
    btn_size = actRow.buttons[2]
    nbtns = numRow.buttons

    root = K.root(L, { title = "KenKen", status = status, board = board, rows = { numRow, actRow }, on_close = on_close })
    UIManager:show(root)
    if not cages then
        newGame(n)
    else
        refresh(true)
    end
end

return WidgetContainer:extend{ name = "kt_kenken", is_doc_only = false }
