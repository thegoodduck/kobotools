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
            background = Blitbuffer.ColorRGB32(242, 230, 216, 0xFF),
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
        background = Blitbuffer.ColorRGB32(139, 80, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Riddles: tap to reveal, got it / missed score =====
local TextBoxWidget = require("ui/widget/textboxwidget")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

-- question (and answer, once revealed) centred in a box
local function stackBoxes(bb, x, y, w, h, parts)
    local boxes, total = {}, 0
    for i, p in ipairs(parts) do
        local tb = TextBoxWidget:new{
            text = p.text, face = Font:getFace("cfont", K.fs(p.px)), bold = p.bold,
            width = w - 60, alignment = "center",
        }
        local gap = i > 1 and (p.gap or 0) or 0
        boxes[i] = { tb = tb, gap = gap, sz = tb:getSize() }
        total = total + gap + boxes[i].sz.h
    end
    local cy = y + math.floor((h - total) / 2)
    for _, b in ipairs(boxes) do
        cy = cy + b.gap
        b.tb:paintTo(bb, x + 30, cy)
        cy = cy + b.sz.h
        b.tb:free()
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.riddles = function(on_close)
    math.randomseed(os.time())
    local DATA = dofile(plugin_dir .. "/data.lua")
    local N = #DATA
    local st = K.settings("riddles")
    local function num(k, d) local v = tonumber(st and st:readSetting(k)); return v or d end
    local idx = num("idx", 1)
    if idx < 1 or idx > N then idx = 1 end
    local got, missed = num("got", 0), num("missed", 0)
    local revealed, scored = false, false

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("idx", idx)
            st:saveSetting("got", got)
            st:saveSetting("missed", missed)
            st:flush()
        end)
    end

    local L = K.layout(3)
    local BW = L.W - 2 * L.side
    local BOARD_H = L.H - L.header - L.status - L.gap - 3 * (L.btn + L.gap)
    local status = K.status(L.W, L.status, 30)
    local root, revealBtn

    local function refresh()
        status.set(string.format("Riddle %d of %d   -   got %d, missed %d", idx, N, got, missed))
        K.setBtn(revealBtn, revealed and "Shown" or "Reveal", revealed)
        root:refresh()
    end

    local function reveal()
        if revealed then return end
        revealed = true
        refresh()
    end

    local function go(i)
        idx = i
        revealed, scored = false, false
        save()
        refresh()
    end

    local function nextRiddle() go(idx % N + 1) end

    local function randomRiddle()
        if N <= 1 then return end
        local r = math.random(N - 1)
        if r >= idx then r = r + 1 end
        go(r)
    end

    -- first tap reveals; a score counts once per riddle and then moves on
    local function score(correct)
        if not revealed then reveal() return end
        if scored then nextRiddle() return end
        scored = true
        if correct then got = got + 1 else missed = missed + 1 end
        save()
        nextRiddle()
    end

    local board = K.board(BW, BOARD_H, function(_, bb, x, y)
        local r = DATA[idx]
        local parts = { { text = r[1], px = 48 } }
        if revealed then
            parts[#parts + 1] = { text = "Answer", px = 30, gap = 50 }
            parts[#parts + 1] = { text = r[2], px = 46, bold = true, gap = 10 }
        else
            parts[#parts + 1] = { text = "Tap the riddle or press Reveal", px = 28, gap = 50 }
        end
        stackBoxes(bb, x, y, BW, BOARD_H, parts)
    end, function() reveal() end)

    local function indent(r) return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r } end
    local row1 = K.row({
        { text = "Reveal", callback = reveal },
        { text = "Next >", callback = nextRiddle },
    }, BW, L.btn, L.gap, 34)
    revealBtn = row1.buttons[1]
    local row2 = K.row({
        { text = "Got it", callback = function() score(true) end },
        { text = "Missed", callback = function() score(false) end },
    }, BW, L.btn, L.gap, 34)
    local row3 = K.row({
        { text = "Random", callback = randomRiddle },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Riddles", status = status, board = board,
        rows = { indent(row1), indent(row2), indent(row3) }, on_close = on_close,
        on_swipe = function(dir)
            if dir == "west" then nextRiddle() elseif dir == "east" then go((idx - 2) % N + 1) end
        end,
    })
    UIManager:show(root)
    refresh()
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_riddles", is_doc_only = false }
