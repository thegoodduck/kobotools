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
            background = Blitbuffer.ColorRGB32(255, 235, 208, 0xFF),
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
        background = Blitbuffer.ColorRGB32(224, 112, 0, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Tic-Tac-Toe =====
local LINES3 = {
    { 1, 2, 3 }, { 4, 5, 6 }, { 7, 8, 9 },
    { 1, 4, 7 }, { 2, 5, 8 }, { 3, 6, 9 },
    { 1, 5, 9 }, { 3, 5, 7 },
}

local function winner(b)
    for _, l in ipairs(LINES3) do
        local a = b[l[1]]
        if a ~= 0 and a == b[l[2]] and a == b[l[3]] then return a, l end
    end
    return nil
end

local function full(b)
    for i = 1, 9 do if b[i] == 0 then return false end end
    return true
end

-- negamax with alpha-beta; returns score from the view of `me` (the side to move)
local function negamax(b, me, depth, alpha, beta)
    local w = winner(b)
    if w then return (w == me) and (10 - depth) or (depth - 10) end
    if full(b) then return 0 end
    local best = -100
    for i = 1, 9 do
        if b[i] == 0 then
            b[i] = me
            local s = -negamax(b, 3 - me, depth + 1, -beta, -alpha)
            b[i] = 0
            if s > best then best = s end
            if best > alpha then alpha = best end
            if alpha >= beta then break end
        end
    end
    return best
end

-- unbeatable move: best minimax score, random among equally good moves
local function aiMove(b, me)
    local empties = 0
    for i = 1, 9 do if b[i] == 0 then empties = empties + 1 end end
    if empties == 9 then
        local corners = { 1, 3, 7, 9 }
        return corners[math.random(4)]
    end
    local best, moves = -100, {}
    for i = 1, 9 do
        if b[i] == 0 then
            b[i] = me
            local s = -negamax(b, 3 - me, 1, -100, 100)
            b[i] = 0
            if s > best then best, moves = s, { i }
            elseif s == best then moves[#moves + 1] = i end
        end
    end
    return moves[math.random(#moves)]
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tictactoe = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("tictactoe")
    local vs_ai, human_first = true, true
    local tally = { ai = { 0, 0, 0 }, p2 = { 0, 0, 0 } } -- ai: you/ai/draw ; p2: X/O/draw
    local x_first = true -- 2-player: does X start?
    if st then
        local v = st:readSetting("vs_ai"); if v ~= nil then vs_ai = v end
        v = st:readSetting("human_first"); if v ~= nil then human_first = v end
        v = st:readSetting("x_first"); if v ~= nil then x_first = v end
        v = st:readSetting("tally"); if type(v) == "table" and v.ai and v.p2 then tally = v end
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("vs_ai", vs_ai)
            st:saveSetting("human_first", human_first)
            st:saveSetting("x_first", x_first)
            st:saveSetting("tally", tally)
            st:flush()
        end)
    end

    -- X = 1 (human in vs-AI mode), O = 2 (AI)
    local B, turn, over, wline, result
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 40)
    local root, btn_mode, btn_start

    local function firstMark()
        if vs_ai then return human_first and 1 or 2 end
        return x_first and 1 or 2
    end

    local function updateStatus()
        local t
        if over then
            if result == 0 then t = "Draw!"
            elseif vs_ai then t = (result == 1) and "You win!" or "AI wins!"
            else t = (result == 1 and "X" or "O") .. " wins!" end
        else
            if vs_ai then t = (turn == 1) and "Your turn (X)" or "AI thinking..."
            else t = (turn == 1 and "X" or "O") .. "'s turn" end
        end
        status.set(t)
    end

    local function finish()
        local w, line = winner(B)
        if w then
            over, wline, result = true, line, w
        elseif full(B) then
            over, result = true, 0
        else
            return false
        end
        local t = vs_ai and tally.ai or tally.p2
        if result == 0 then t[3] = t[3] + 1 else t[result] = t[result] + 1 end
        save()
        return true
    end

    local function maybeAI()
        if vs_ai and not over and turn == 2 then
            local m = aiMove(B, 2)
            B[m] = 2
            turn = 1
            finish()
        end
    end

    local function newGame()
        B = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
        over, wline, result = false, nil, nil
        turn = firstMark()
        maybeAI()
        updateStatus()
    end

    local function paint(self, bb, x, y)
        local size = math.floor(L.board - 100 * L.u)
        local cell = math.floor(size / 3)
        size = cell * 3
        local gx = x + math.floor((L.board - size) / 2)
        local gy = y
        if wline then
            for _, i in ipairs(wline) do
                local r, c = math.floor((i - 1) / 3), (i - 1) % 3
                bb:paintRect(gx + c * cell, gy + r * cell, cell, cell, Blitbuffer.COLOR_GRAY_D)
            end
        end
        local t = math.floor(10 * L.u)
        for k = 1, 2 do
            bb:paintRect(gx + k * cell - math.floor(t / 2), gy + 6, t, size - 12, BLACK)
            bb:paintRect(gx + 6, gy + k * cell - math.floor(t / 2), size - 12, t, BLACK)
        end
        for i = 1, 9 do
            local r, c = math.floor((i - 1) / 3), (i - 1) % 3
            local cx, cy = gx + c * cell + math.floor(cell / 2), gy + r * cell + math.floor(cell / 2)
            if B[i] == 1 then
                local e = math.floor(cell * 0.28)
                local w = math.floor(24 * L.u)
                local KK = package.loaded["ktkit"]
                local xc = KK and KK.C.red or BLACK
                if KK then KK.line(bb, cx - e, cy - e, cx + e, cy + e, w, xc); KK.line(bb, cx - e, cy + e, cx + e, cy - e, w, xc)
                else K.line(bb, cx - e, cy - e, cx + e, cy + e, w, BLACK); K.line(bb, cx - e, cy + e, cx + e, cy - e, w, BLACK) end
            elseif B[i] == 2 then
                local KK = package.loaded["ktkit"]
                if KK then KK.ring(bb, cx, cy, math.floor(cell * 0.32), KK.C.blue, math.floor(22 * L.u))
                else bb:paintCircle(cx, cy, math.floor(cell * 0.32), BLACK, math.floor(22 * L.u)) end
            end
        end
        -- tally strip
        local line
        if vs_ai then
            line = string.format("You %d    AI %d    Draws %d", tally.ai[1], tally.ai[2], tally.ai[3])
        else
            line = string.format("X %d    O %d    Draws %d", tally.p2[1], tally.p2[2], tally.p2[3])
        end
        K.drawText(bb, line, math.floor(34 * L.u), x, y + size + 6, L.board, L.board - size - 6, false, false)
    end

    local function onTap(_, bx, by)
        if over then return end
        if vs_ai and turn ~= 1 then return end
        local size = math.floor(L.board - 100 * L.u)
        local cell = math.floor(size / 3)
        local ox = math.floor((L.board - cell * 3) / 2)
        local c, r = math.floor((bx - ox) / cell), math.floor(by / cell)
        if bx < ox or c < 0 or c > 2 or r < 0 or r > 2 then return end
        local i = r * 3 + c + 1
        if B[i] ~= 0 then return end
        B[i] = turn
        turn = 3 - turn
        finish()
        maybeAI()
        updateStatus()
        root:refresh(over)
    end

    local board = K.board(L.board, L.board, paint, onTap)

    local function modeText() return vs_ai and "Mode: vs AI" or "Mode: 2 players" end
    local function startText()
        if vs_ai then return human_first and "You start" or "AI starts" end
        return x_first and "X starts" or "O starts"
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row1 = K.row({
        { text = modeText(), callback = function()
            vs_ai = not vs_ai
            K.setBtn(btn_mode, modeText()); K.setBtn(btn_start, startText())
            save(); newGame(); root:refresh(true)
        end },
        { text = startText(), callback = function()
            if vs_ai then human_first = not human_first else x_first = not x_first end
            K.setBtn(btn_start, startText())
            save(); newGame(); root:refresh(true)
        end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    btn_mode, btn_start = row1.buttons[1], row1.buttons[2]
    local row2 = K.row({
        { text = "New Game", callback = function() newGame(); root:refresh(true) end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)

    root = K.root(L, {
        title = "Tic-Tac-Toe", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    newGame()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_tictactoe", is_doc_only = false }
