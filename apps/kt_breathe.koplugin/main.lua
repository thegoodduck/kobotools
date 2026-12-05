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
            background = Blitbuffer.ColorRGB32(221, 227, 245, 0xFF),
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
        background = Blitbuffer.ColorRGB32(16, 48, 128, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Breathe: guided breathing patterns with a timed session =====
-- One 1-second tick (UIManager:scheduleIn) drives everything; no other timers.
local TextBoxWidget = require("ui/widget/textboxwidget")
local PATTERNS = {
    { name = "Box 4-4-4-4", short = "Box 4-4-4-4", phases = { { "Inhale", 4 }, { "Hold", 4 }, { "Exhale", 4 }, { "Hold", 4 } } },
    { name = "4-7-8", short = "4-7-8", phases = { { "Inhale", 4 }, { "Hold", 7 }, { "Exhale", 8 } } },
    { name = "Coherent 5-5", short = "Coherent 5-5", phases = { { "Inhale", 5 }, { "Exhale", 5 } } },
}
local MINUTES = { 1, 3, 5 }

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.breathe = function(on_close)
    local st = K.settings("breathe")
    local function num(k, d) local v = tonumber(st and st:readSetting(k)); return v or d end
    local pat = num("pattern", 1)
    if pat < 1 or pat > #PATTERNS then pat = 1 end
    local mi = num("minutes", 2)
    if mi < 1 or mi > #MINUTES then mi = 2 end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("pattern", pat)
            st:saveSetting("minutes", mi)
            st:flush()
        end)
    end

    -- session state
    local running, started, finished = false, false, false
    local total, phase, left, cycles = 0, 1, 0, 0

    local L = K.layout(3)
    local BW = L.W - 2 * L.side
    local BOARD_H = L.H - L.header - L.status - L.gap - 3 * (L.btn + L.gap)
    local status = K.status(L.W, L.status, 30)
    local root, startBtn, patBtns, minBtns
    local tick

    local function curPat() return PATTERNS[pat] end

    local function clock(s) return string.format("%d:%02d", math.floor(s / 60), s % 60) end

    local function refreshLabels()
        status.set(string.format("%s   -   %d min   -   cycle %d", curPat().short, MINUTES[mi], cycles))
        for k, b in ipairs(patBtns) do K.setBtn(b, PATTERNS[k].short, k == pat) end
        for k, b in ipairs(minBtns) do K.setBtn(b, MINUTES[k] .. " min", k == mi) end
        K.setBtn(startBtn, running and "Pause" or ((started and not finished) and "Resume" or "Start"), running)
    end

    local function stop()
        running = false
        UIManager:unschedule(tick)
    end

    local function reset()
        stop()
        started, finished = false, false
        total, phase, left, cycles = 0, 1, 0, 0
        refreshLabels()
        UIManager:setDirty(root, "ui")
    end

    local function finish()
        stop()
        finished = true
        refreshLabels()
        UIManager:setDirty(root, "ui")
    end

    function tick()
        if not running then return end
        total = total - 1
        left = left - 1
        local changed = false
        if left <= 0 then
            changed = true
            phase = phase % #curPat().phases + 1
            if phase == 1 then cycles = cycles + 1 end
            left = curPat().phases[phase][2]
        end
        if total <= 0 then return finish() end
        refreshLabels()
        UIManager:setDirty(root, changed and "ui" or "fast")
        UIManager:scheduleIn(1, tick)
    end

    local function start()
        if finished then reset() end
        if running then
            stop()
            refreshLabels()
            UIManager:setDirty(root, "ui")
            return
        end
        if not started then
            started = true
            total = MINUTES[mi] * 60
            phase, cycles = 1, 0
            left = curPat().phases[1][2]
        end
        running = true
        refreshLabels()
        UIManager:setDirty(root, "ui")
        UIManager:scheduleIn(1, tick)
    end

    local function choose(p, m)
        if running then return end
        if started or finished then reset() end
        if p then pat = p end
        if m then mi = m end
        save()
        refreshLabels()
        UIManager:setDirty(root, "ui")
    end

    local board = K.board(BW, BOARD_H, function(_, bb, x, y)
        local label, count, foot
        if finished then
            label, count = "Well done", ""
            foot = string.format("%d full cycles", cycles)
        elseif not started then
            label, count = "Get comfortable", tostring(curPat().phases[1][2])
            foot = "Press Start, then follow the phase"
        else
            label = curPat().phases[phase][1]
            count = tostring(left)
            foot = string.format("%s left   -   cycle %d", clock(total), math.max(cycles, 1))
        end
        local parts = {
            { text = label, px = 110, bold = true },
            { text = count, px = 260, bold = true, gap = 20 },
            { text = foot, px = 38, gap = 30 },
        }
        local boxes, sum = {}, 0
        for i, pt in ipairs(parts) do
            local tb = TextBoxWidget:new{ text = pt.text, face = Font:getFace("cfont", K.fs(pt.px)), bold = pt.bold,
                width = BW - 40, alignment = "center" }
            local gap = i > 1 and pt.gap or 0
            boxes[i] = { tb = tb, gap = gap, sz = tb:getSize() }
            sum = sum + gap + boxes[i].sz.h
        end
        local cy = y + math.floor((BOARD_H - sum) / 2)
        for _, b in ipairs(boxes) do
            cy = cy + b.gap
            b.tb:paintTo(bb, x + 20, cy)
            cy = cy + b.sz.h
            b.tb:free()
        end
    end)

    local function indent(r) return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r } end
    local row1 = K.row({
        { text = PATTERNS[1].short, callback = function() choose(1, nil) end },
        { text = PATTERNS[2].short, callback = function() choose(2, nil) end },
        { text = PATTERNS[3].short, callback = function() choose(3, nil) end },
    }, BW, L.btn, L.gap, 30)
    patBtns = row1.buttons
    local row2 = K.row({
        { text = "1 min", callback = function() choose(nil, 1) end },
        { text = "3 min", callback = function() choose(nil, 2) end },
        { text = "5 min", callback = function() choose(nil, 3) end },
    }, BW, L.btn, L.gap, 30)
    minBtns = row2.buttons
    local row3 = K.row({
        { text = "Start", callback = start },
        { text = "Reset", callback = reset },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 30)
    startBtn = row3.buttons[1]

    root = K.root(L, {
        title = "Breathe", status = status, board = board,
        rows = { indent(row1), indent(row2), indent(row3) }, on_close = on_close,
    })
    -- stop the tick before the screen closes so nothing is left scheduled
    local close = root.exit
    function root:exit()
        stop()
        close(self)
    end
    UIManager:show(root)
    refreshLabels()
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_breathe", is_doc_only = false }
