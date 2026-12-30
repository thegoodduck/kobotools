-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local unpack52 = table.unpack or unpack -- LuaJIT without 5.2 compatibility has only the global unpack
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
-- ===== Kalah logic =====
-- ENGINE START
-- pits 1..6 = player 1 (bottom, left->right), 7 = P1 store, 8..13 = player 2 (top, right->left), 14 = P2 store
local function newPits()
    local p = {}
    for i = 1, 14 do p[i] = 4 end
    p[7], p[14] = 0, 0
    return p
end

-- sow pit `pit` for player `who`, mutating p. returns next player (0 = game over), last pit, captured
local function sow(p, pit, who)
    local seeds = p[pit]
    p[pit] = 0
    local skip = (who == 1) and 14 or 7
    local own = (who == 1) and 7 or 14
    local i = pit
    while seeds > 0 do
        i = i % 14 + 1
        if i ~= skip then p[i] = p[i] + 1; seeds = seeds - 1 end
    end
    local nxt, cap = 3 - who, 0
    if i == own then
        nxt = who
    else
        local mine = (who == 1 and i <= 6) or (who == 2 and i >= 8 and i <= 13)
        if mine and p[i] == 1 and p[14 - i] > 0 then
            cap = p[14 - i] + 1
            p[own] = p[own] + cap
            p[i], p[14 - i] = 0, 0
        end
    end
    local s1, s2 = 0, 0
    for k = 1, 6 do s1 = s1 + p[k]; s2 = s2 + p[k + 7] end
    if s1 == 0 or s2 == 0 then
        p[7] = p[7] + s1; p[14] = p[14] + s2
        for k = 1, 6 do p[k] = 0; p[k + 7] = 0 end
        nxt = 0
    end
    return nxt, i, cap
end

local pool = {}
for d = 0, 12 do pool[d] = {} end

local nodes = 0
local function search(p, who, depth, alpha, beta)
    nodes = nodes + 1
    local own = (who == 1) and 7 or 14
    local opp = 21 - own
    if depth <= 0 then
        local mine, theirs = 0, 0
        local lo, lo2 = (who == 1) and 0 or 7, (who == 1) and 7 or 0
        for k = 1, 6 do mine = mine + p[lo + k]; theirs = theirs + p[lo2 + k] end
        return (p[own] - p[opp]) * 10 + (mine - theirs)
    end
    local lo = (who == 1) and 0 or 7
    local q = pool[depth]
    for k = 6, 1, -1 do
        local pit = lo + k
        if p[pit] > 0 then
            for j = 1, 14 do q[j] = p[j] end
            local nxt = sow(q, pit, who)
            local sc
            if nxt == 0 then
                sc = (q[own] - q[opp]) * 1000
            elseif nxt == who then
                sc = search(q, who, depth - 1, alpha, beta)
            else
                sc = -search(q, nxt, depth - 1, -beta, -alpha)
            end
            if sc > alpha then alpha = sc end
            if alpha >= beta then break end
        end
    end
    return alpha
end

local DEPTHS = { 2, 5, 9 }
local LEVEL_NAMES = { "Easy", "Normal", "Hard" }

-- choose pit for player `who`; returns pit index
local function chooseMove(p, who, level)
    local lo = (who == 1) and 0 or 7
    local depth = DEPTHS[level] or 4
    local moves = {}
    for k = 6, 1, -1 do if p[lo + k] > 0 then moves[#moves + 1] = lo + k end end
    if #moves == 0 then return nil end
    if level == 1 and math.random() < 0.25 then return moves[math.random(#moves)] end
    local own = (who == 1) and 7 or 14
    local opp = 21 - own
    local best, bs = moves[1], -1e18
    local q = {}
    nodes = 0
    for _, pit in ipairs(moves) do
        for j = 1, 14 do q[j] = p[j] end
        local nxt = sow(q, pit, who)
        local sc
        if nxt == 0 then sc = (q[own] - q[opp]) * 1000
        elseif nxt == who then sc = search(q, who, depth - 1, bs, 1e18)
        else sc = -search(q, nxt, depth - 1, -1e18, -bs) end
        if sc > bs then best, bs = pit, sc end
    end
    return best
end
-- ENGINE END
-- ===== end logic =====
-- ===== Mancala UI =====
local GRAY_9, GRAY_B, GRAY_D = Blitbuffer.COLOR_GRAY_9, Blitbuffer.COLOR_GRAY_B, Blitbuffer.COLOR_GRAY_D
local GRAY_E = Blitbuffer.COLOR_GRAY_E

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("mancala")
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 36)
    local root, btn_mode, btn_level
    local p, turn, over, last = newPits(), 1, false, nil
    local mode, level = "ai", 2
    local hist = {}
    local tally = { ai = { 0, 0, 0 }, two = { 0, 0, 0 } }
    local msg, busy = nil, false
    local moves_done = 0

    local function validPits(t)
        if type(t) ~= "table" or #t ~= 14 then return false end
        local s = 0
        for i = 1, 14 do if type(t[i]) ~= "number" or t[i] < 0 then return false end s = s + t[i] end
        return s == 48
    end
    if st then
        local v = st:readSetting("mode"); if v == "ai" or v == "two" then mode = v end
        v = st:readSetting("level"); if v == 1 or v == 2 or v == 3 then level = v end
        v = st:readSetting("tally")
        if type(v) == "table" then
            for _, k in ipairs({ "ai", "two" }) do
                if type(v[k]) == "table" then
                    for j = 1, 3 do tally[k][j] = tonumber(v[k][j]) or 0 end
                end
            end
        end
        v = st:readSetting("game")
        if type(v) == "table" and validPits(v.p) and (v.turn == 0 or v.turn == 1 or v.turn == 2) then
            p, turn, last = v.p, v.turn, v.last
            over = (v.turn == 0)
        end
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("mode", mode); st:saveSetting("level", level)
            st:saveSetting("tally", tally)
            st:saveSetting("game", { p = p, turn = turn, last = last })
            st:flush()
        end)
    end

    local function names()
        if mode == "ai" then return "You", "Computer" end
        return "Player 1", "Player 2"
    end

    local function statusText()
        if msg then return msg end
        local n1, n2 = names()
        if over then
            if p[7] > p[14] then return (mode == "ai" and "You win!" or "Player 1 wins!") .. "  " .. p[7] .. " - " .. p[14]
            elseif p[14] > p[7] then return (mode == "ai" and "Computer wins." or "Player 2 wins!") .. "  " .. p[7] .. " - " .. p[14]
            else return "Draw  " .. p[7] .. " - " .. p[14] end
        end
        if busy then return "Computer is thinking..." end
        if turn == 1 then return mode == "ai" and "Your move - tap a pit" or "Player 1 (bottom) to move" end
        return "Player 2 (top) to move"
    end

    local function refresh(full)
        status.set(statusText())
        if btn_mode then K.setBtn(btn_mode, mode == "ai" and "vs AI" or "2 Players", false) end
        if btn_level then K.setBtn(btn_level, mode == "ai" and LEVEL_NAMES[level] or "-", false) end
        root:refresh(full)
    end

    local function finishIfOver()
        if turn ~= 0 then return end
        over = true
        local t = tally[mode]
        if p[7] > p[14] then t[1] = t[1] + 1
        elseif p[14] > p[7] then t[2] = t[2] + 1
        else t[3] = t[3] + 1 end
    end

    local function aiTurn()
        busy = true
        refresh(false)
        UIManager:scheduleIn(0.4, function()
            if not busy then return end
            local pit = chooseMove(p, 2, level)
            busy = false
            if pit then
                hist[#hist + 1] = { p = { unpack52(p) }, turn = 2, last = last }
                local q = { unpack52(p) }
                local nxt, lp, cap = sow(q, pit, 2)
                p, turn, last = q, nxt, lp
                moves_done = moves_done + 1
                msg = nil
                if cap > 0 then msg = "Computer captured " .. cap .. " seeds" end
                if nxt == 2 then msg = "Computer gets an extra turn" end
                finishIfOver()
            end
            save()
            refresh(over or moves_done % 10 == 0)
            if not over and turn == 2 and mode == "ai" then aiTurn() end
        end)
    end

    local function play(pit)
        if busy or over then return end
        if mode == "ai" and turn ~= 1 then return end
        local lo = (turn == 1) and 0 or 7
        if pit <= lo or pit > lo + 6 or p[pit] == 0 then return end
        local who = turn
        hist[#hist + 1] = { p = { unpack52(p) }, turn = turn, last = last }
        if #hist > 300 then table.remove(hist, 1) end
        local q = { unpack52(p) }
        local nxt, lp, cap = sow(q, pit, who)
        p, turn, last = q, nxt, lp
        moves_done = moves_done + 1
        msg = nil
        if cap > 0 then msg = "Captured " .. cap .. " seeds!" end
        if nxt == who then msg = "Extra turn - go again!" end
        finishIfOver()
        save()
        refresh(over or moves_done % 10 == 0)
        if not over and mode == "ai" and turn == 2 then aiTurn() end
    end

    local function newGame()
        busy = false
        p, turn, over, last, hist, msg = newPits(), 1, false, nil, {}, nil
        save()
        refresh(true)
    end
    local function undo()
        if busy then return end
        local h
        if mode == "ai" then
            while #hist > 0 do
                local x = table.remove(hist)
                if x.turn == 1 then h = x break end
            end
        else
            h = table.remove(hist)
        end
        if not h then msg = "Nothing to undo" refresh(false) return end
        p, turn, last, over, msg = h.p, h.turn, h.last, false, nil
        save()
        refresh(false)
    end

    -- ---- geometry (relative to the board widget) ----
    local BW = L.W - 2 * L.side
    local SW = math.floor(BW * 0.13)           -- store width
    local PY = math.floor(46 * L.u)              -- panel top
    local PH = math.floor(600 * L.u)             -- panel height
    local CW = math.floor((BW - 2 * SW - 24 * L.u) / 6)
    local PX = SW + math.floor(12 * L.u)
    local R = math.floor(math.min(CW / 2 - 6, 58 * L.u))
    local function pitCenter(i)
        local col, cy
        if i <= 6 then col, cy = i, PY + math.floor(PH * 0.74)
        else col, cy = 14 - i, PY + math.floor(PH * 0.26) end
        return PX + (col - 1) * CW + math.floor(CW / 2), cy
    end

    local function dots(bb, cx, cy, n, r)
        -- up to 12 dots on a ring of radius r
        n = math.min(n, 12)
        for k = 0, n - 1 do
            local a = (k / n) * 2 * math.pi - math.pi / 2
            local dx, dy = math.floor(r * math.cos(a) + 0.5), math.floor(r * math.sin(a) + 0.5)
            bb:paintCircle(cx + dx, cy + dy, 6, BLACK, 6)
        end
    end

    local function onTap(_, px, py)
        if busy or over then return end
        local lo = (turn == 1) and 0 or 7
        for k = 1, 6 do
            local i = lo + k
            local cx, cy = pitCenter(i)
            if math.abs(px - cx) <= CW / 2 and math.abs(py - cy) <= PH * 0.25 then
                if p[i] > 0 then play(i) else msg = "That pit is empty" refresh(false) end
                return
            end
        end
    end

    local function paintStore(bb, x, y, who)
        local idx = (who == 1) and 7 or 14
        local h = PH
        bb:paintRoundedRect(x, y, SW, h, GRAY_E, 20)
        bb:paintBorder(x, y, SW, h, 5, BLACK, 20)
        local n = p[idx]
        K.drawText(bb, tostring(n), 64, x, y + 6, SW, 90, false, true)
        -- dots grid
        local cols = 3
        local sp = math.floor(SW / (cols + 0.6))
        local gx = x + math.floor((SW - sp * (cols - 1)) / 2)
        local gy = y + 120
        for k = 0, math.min(n, 48) - 1 do
            local c, r = k % cols, math.floor(k / cols)
            bb:paintCircle(gx + c * sp, gy + r * (sp - 4), 8, BLACK, 8)
        end
    end

    local function paint(self, bb, bx, by)
        bb:paintRect(bx, by, BW, L.board, WHITE)
        local n1, n2 = names()
        K.drawText(bb, n2 .. (turn == 2 and not over and "  ◀" or ""), 34, bx + SW, by, BW - 2 * SW, PY - 4, false, true)
        K.drawText(bb, n1 .. (turn == 1 and not over and "  ◀" or ""), 34, bx + SW, by + PY + PH + 4, BW - 2 * SW, 40, false, true)
        -- board body
        bb:paintRoundedRect(bx + SW - 8, by + PY, BW - 2 * SW + 16, PH, GRAY_D, 20)
        paintStore(bb, bx, by + PY, 2)
        paintStore(bb, bx + BW - SW, by + PY, 1)
        local lo = (turn == 1) and 0 or 7
        for i = 1, 13 do
            if i ~= 7 then
                local cx, cy = pitCenter(i)
                cx, cy = bx + cx, by + cy
                local n = p[i]
                local mine = (not over) and (i > lo and i <= lo + 6) and n > 0
                    and not (mode == "ai" and turn == 2)
                bb:paintCircle(cx, cy, R, BLACK, R)
                local KK = package.loaded["ktkit"]
                if KK then KK.circle(bb, cx, cy, R - 4, mine and KK.C.lyellow or KK.C.wood) else bb:paintCircle(cx, cy, R - 4, mine and WHITE or GRAY_E, R - 4) end
                if i == last then
                    bb:paintCircle(cx, cy, R - 8, BLACK, 4)
                end
                if mine then bb:paintCircle(cx, cy, R, BLACK, 8) end
                dots(bb, cx, cy, n, R * 0.72)
                K.drawText(bb, tostring(n), math.floor(R * 0.75), cx - R, cy - R, 2 * R, 2 * R,
                    false, true)
            end
        end
        -- tally panel
        local ty = by + PY + PH + 60
        local t = tally[mode]
        local a, b = (mode == "ai") and "You" or "P1", (mode == "ai") and "CPU" or "P2"
        bb:paintBorder(bx, ty, BW, 150, 3, BLACK, 12)
        K.drawText(bb, "Games won", 28, bx, ty + 6, BW, 40, false, false)
        K.drawText(bb, string.format("%s %d      %s %d      Draws %d", a, t[1], b, t[2], t[3]), 40, bx, ty + 50, BW, 56, false, true)
        local info = over and string.format("Final score  %d - %d", p[7], p[14])
            or string.format("Store %d - %d    Seeds on board %d", p[7], p[14],
                48 - p[7] - p[14])
        K.drawText(bb, info, 30, bx, ty + 100, BW, 44, false, false)
        -- rules hint
        K.drawText(bb, "Last seed in your store = extra turn.  Last in your empty pit = capture.", 26,
            bx, ty + 160, BW, 40, false, false)
    end

    local board = K.board(BW, L.board, paint, onTap)
    local row1 = K.row({
        { text = "New", callback = newGame },
        { text = mode == "ai" and "vs AI" or "2 Players", callback = function()
            mode = (mode == "ai") and "two" or "ai"
            newGame()
        end },
        { text = LEVEL_NAMES[level], callback = function()
            if mode ~= "ai" then return end
            level = level % 3 + 1
            save(); refresh(false)
        end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    btn_mode, btn_level = row1.buttons[2], row1.buttons[3]
    local row2 = K.row({
        { text = "Undo", callback = undo },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, { title = "Mancala", status = status, board = board, rows = { row1, row2 }, on_close = on_close })
    UIManager:show(root)
    refresh(true)
    if not over and mode == "ai" and turn == 2 then aiTurn() end
end

return __kt_app
