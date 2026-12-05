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
            background = Blitbuffer.ColorRGB32(221, 230, 255, 0xFF),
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
        background = Blitbuffer.ColorRGB32(32, 80, 208, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Nim =====
local MAXS = 7 -- sticks per heap (slots across the board)

local function xor(a, b)
    local r, p = 0, 1
    while a > 0 or b > 0 do
        if (a % 2) ~= (b % 2) then r = r + p end
        a, b = math.floor(a / 2), math.floor(b / 2)
        p = p * 2
    end
    return r
end

-- Returns heap index and its new size (taking sticks from the heap down to that size).
-- Normal play: move to nim-sum 0 (xor strategy). Misere: same, except the endgame where
-- every heap is 0 or 1, which is won by leaving an odd number of single-stick heaps.
local function optimalMove(h, misere)
    local big, bigIdx, ones, x = 0, nil, 0, 0
    for i, v in ipairs(h) do
        x = xor(x, v)
        if v >= 2 then big = big + 1; bigIdx = i
        elseif v == 1 then ones = ones + 1 end
    end
    if misere and big == 0 then
        for i, v in ipairs(h) do
            if v == 1 then return i, 0 end
        end
        return nil
    end
    if misere and big == 1 then
        return bigIdx, (ones % 2 == 1) and 0 or 1
    end
    if x ~= 0 then
        for i, v in ipairs(h) do
            local t = xor(v, x)
            if t < v then return i, t end
        end
    end
    -- lost position (or nothing better): take one stick from the largest heap
    local bi, bv = nil, 0
    for i, v in ipairs(h) do
        if v > bv then bi, bv = i, v end
    end
    if bi then return bi, bv - 1 end
    return nil
end

local function num(x) return type(x) == "number" and x or 0 end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nim = function(on_close)
    local st = K.settings("nim")
    local heaps, nheaps, misere, level = {}, 3, false, "easy"
    local turn = "you"          -- "you" | "ai" | "over"
    local msg = nil
    local stats = { won = 0, lost = 0 }
    local closed = false

    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local bw, bh = L.W - 2 * L.side, L.board
    local slotW = math.floor(bw / MAXS)
    local stw = math.floor(44 * L.u)
    local root, row1, row2

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("heaps", heaps)
            st:saveSetting("nheaps", nheaps)
            st:saveSetting("misere", misere)
            st:saveSetting("level", level)
            st:saveSetting("turn", turn)
            st:saveSetting("stats", stats)
            st:flush()
        end)
    end

    local function updateStatus()
        local t
        if turn == "over" then
            t = msg or "Game over"
        elseif turn == "ai" then
            t = "AI is thinking..."
        else
            t = msg or "Your turn: tap a stick"
        end
        status.set(string.format("%s   W%d L%d", t, stats.won, stats.lost))
    end

    local function syncButtons()
        K.setBtn(row1.buttons[2], misere and "Play: Misere" or "Play: Normal", misere)
        K.setBtn(row2.buttons[1], level == "easy" and "Level: Easy" or "Level: Hard", level == "hard")
        K.setBtn(row2.buttons[2], "Heaps: " .. nheaps, false)
    end

    local schedule

    -- after a move by `who`: check for the end, else pass the turn
    local function afterMove(who)
        local total = 0
        for _, v in ipairs(heaps) do total = total + v end
        if total == 0 then
            turn = "over"
            -- whoever took the last stick wins in normal play, loses in misere
            local youWon = (who == "you") == (not misere)
            if youWon then
                stats.won = stats.won + 1
                msg = "You win!"
            else
                stats.lost = stats.lost + 1
                msg = "AI wins"
            end
        else
            turn = (who == "you") and "ai" or "you"
            if turn == "ai" then schedule() end
        end
        updateStatus(); save(); root:refresh(turn == "over")
    end

    local function aiMove()
        local r, nv
        if level == "easy" and math.random() < 0.35 then
            -- Easy: sometimes plays a random legal take instead of the best one
            local opts = {}
            for i, v in ipairs(heaps) do
                if v > 0 then opts[#opts + 1] = i end
            end
            r = opts[math.random(#opts)]
            nv = math.random(0, heaps[r] - 1)
        else
            r, nv = optimalMove(heaps, misere)
        end
        local taken = heaps[r] - nv
        heaps[r] = nv
        msg = string.format("AI took %d from heap %d", taken, r)
        afterMove("ai")
    end

    schedule = function()
        UIManager:scheduleIn(1, function()
            if closed or turn ~= "ai" then return end
            aiMove()
        end)
    end

    local function newGame()
        heaps = {}
        for i = 1, nheaps do heaps[i] = math.random(1, MAXS) end
        msg = nil
        turn = math.random() < 0.5 and "you" or "ai"
        updateStatus(); save(); root:refresh(true)
        if turn == "ai" then schedule() end
    end

    local function onTap(_, bx, by)
        if turn ~= "you" then return end
        local rowH = math.floor(bh / nheaps)
        local r = math.floor(by / rowH) + 1
        local j = math.floor(bx / slotW) + 1
        if r < 1 or r > nheaps or j < 1 or j > MAXS or j > heaps[r] then return end
        heaps[r] = j - 1 -- takes stick j and every stick to its right
        msg = nil
        afterMove("you")
    end

    local function paint(self, bb, x, y)
        local rowH = math.floor(bh / nheaps)
        for r = 1, nheaps do
            local ry = y + (r - 1) * rowH
            for j = 1, heaps[r] do
                local cx = x + (j - 1) * slotW + math.floor(slotW / 2)
                local KK = package.loaded["ktkit"]
                if KK then
                    KK.fill(bb, cx - math.floor(stw / 2), ry + math.floor(rowH * 0.1), stw, math.floor(rowH * 0.8), KK.C.wood)
                    KK.circle(bb, cx, ry + math.floor(rowH * 0.12), math.floor(stw * 0.8), KK.C.red)
                else bb:paintRect(cx - math.floor(stw / 2), ry + math.floor(rowH * 0.1), stw, math.floor(rowH * 0.8), BLACK) end
            end
        end
    end

    local board = K.board(bw, bh, paint, onTap)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    row1 = K.row({
        { text = "New Game", callback = function() newGame() end },
        { text = "Play: Normal", callback = function()
            misere = not misere
            syncButtons(); newGame()
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, bw, L.btn, L.gap, 34)
    row2 = K.row({
        { text = "Level: Easy", callback = function()
            level = (level == "easy") and "hard" or "easy"
            syncButtons(); updateStatus(); save(); root:refresh()
        end },
        { text = "Heaps: 3", callback = function()
            nheaps = nheaps < 5 and nheaps + 1 or 3 -- 3 -> 4 -> 5 -> 3
            syncButtons(); newGame()
        end },
    }, bw, L.btn, L.gap, 34)

    local function done()
        closed = true
        on_close()
    end

    -- restore a saved game
    if st then
        local h = st:readSetting("heaps")
        local nh = st:readSetting("nheaps")
        if type(nh) == "number" and nh >= 3 and nh <= 5 then nheaps = nh end
        misere = st:readSetting("misere") == true
        if st:readSetting("level") == "hard" then level = "hard" end
        local s = st:readSetting("stats")
        if type(s) == "table" then stats = { won = num(s.won), lost = num(s.lost) } end
        if type(h) == "table" and #h == nheaps then
            local okay = true
            for i = 1, nheaps do
                if type(h[i]) ~= "number" or h[i] < 0 or h[i] > MAXS then okay = false end
            end
            local t = st:readSetting("turn")
            if okay and (t == "you" or t == "ai" or t == "over") then
                heaps = h
                turn = t
            end
        end
    end
    if #heaps ~= nheaps then
        heaps = {}
        for i = 1, nheaps do heaps[i] = math.random(1, MAXS) end
        turn = math.random() < 0.5 and "you" or "ai"
    end

    root = K.root(L, {
        title = "Nim", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = done,
    })
    syncButtons()
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
    if turn == "ai" then schedule() end
end

return WidgetContainer:extend{ name = "kt_nim", is_doc_only = false }
