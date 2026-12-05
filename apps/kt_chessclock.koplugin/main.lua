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

-- ===== Chess Clock =====
local InfoMessage = require("ui/widget/infomessage")

-- os.time() has whole-second resolution. ffi/util gettime() reads the same wall clock as
-- (seconds, microseconds), so its microseconds supply the fractional part. Falls back to
-- os.time() when ffi/util is not available.
local ffiutil = nil
do
    local ok, m = pcall(require, "ffi/util")
    if ok and type(m) == "table" and type(m.gettime) == "function" then ffiutil = m end
end
local function nowSec()
    if ffiutil then
        local s, us = ffiutil.gettime()
        return s + us / 1000000
    end
    return os.time() + 0.0
end

local PRESETS = {
    { label = "1+0  Bullet", base = 60, inc = 0 },
    { label = "3+2  Blitz", base = 180, inc = 2 },
    { label = "5+0  Blitz", base = 300, inc = 0 },
    { label = "10+0  Rapid", base = 600, inc = 0 },
    { label = "15+10  Rapid", base = 900, inc = 10 },
    { label = "30+0  Classical", base = 1800, inc = 0 },
}

-- centred text, freed after painting (no caching: the clock text changes every second)
local function ctext(bb, s, px, x, y, w, h, white, bold)
    local tw = TextWidget:new{ text = s, face = Font:getFace("cfont", K.fs(px)), bold = bold,
        fgcolor = white and WHITE or BLACK }
    local sz = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - sz.w) / 2), y + math.floor((h - sz.h) / 2))
    tw:free()
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chessclock = function(on_close)
    local st = K.settings("chessclock")
    local pi = st and st:readSetting("preset")
    if type(pi) ~= "number" or not PRESETS[pi] then pi = 4 end
    local base, inc = PRESETS[pi].base, PRESETS[pi].inc
    local rem = { base, base }          -- seconds left as of tturn (for the active player)
    local active, state, tturn, loser = nil, "ready", 0, nil   -- state: ready|running|paused|over

    local L = K.layout(1)
    local BW = L.W - 2 * L.side
    local BH = L.H - L.header - L.status - L.gap - (L.btn + L.gap) - L.bottom
    local HALF = math.floor(BH / 2)
    local status = K.status(L.W, L.status, 34)
    local root, row, tick, presetRoot

    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w }
    end

    local function remaining(p)
        if state == "running" and active == p then return rem[p] - (nowSec() - tturn) end
        return rem[p]
    end

    local function fmt(sec)
        local t = math.max(0, math.ceil(sec))
        local h, m, s = math.floor(t / 3600), math.floor((t % 3600) / 60), t % 60
        if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
        return string.format("%d:%02d", m, s)
    end

    local function repaint()
        if root then UIManager:setDirty(root, "ui") end
    end

    local function stopTicks()
        if tick then UIManager:unschedule(tick) end
    end

    local function startTicks()
        stopTicks()
        UIManager:scheduleIn(1, tick)
    end

    local function syncUI()
        local text
        if state == "ready" then text = "Preset " .. PRESETS[pi].label .. "   tap your half to start"
        elseif state == "running" then text = "Player " .. active .. " to move"
        elseif state == "paused" then text = "Paused"
        else text = "Player " .. (3 - loser) .. " wins on time" end
        status.set(text)
        if row then
            K.setBtn(row.buttons[1], state == "paused" and "Resume" or "Pause")
            row.buttons[1].enabled = (state == "running" or state == "paused")
            row.buttons[3].enabled = (state ~= "running")
        end
        repaint()
    end

    local function flagFell(p)
        rem[p] = 0
        loser = p
        state = "over"
        stopTicks()
        syncUI()
        UIManager:show(InfoMessage:new{
            text = string.format("Player %d's flag has fallen.\nPlayer %d wins.", p, 3 - p),
            timeout = 8,
        })
    end

    tick = function()
        if state ~= "running" then return end
        if remaining(active) <= 0 then flagFell(active); return end
        repaint()
        UIManager:scheduleIn(1, tick)
    end

    local function reset()
        rem = { base, base }
        active, loser, state = nil, nil, "ready"
        stopTicks()
        syncUI()
    end

    local function togglePause()
        if state == "running" then
            rem[active] = remaining(active)
            state = "paused"
            stopTicks()
        elseif state == "paused" then
            state, tturn = "running", nowSec()
            startTicks()
        else
            return
        end
        syncUI()
    end

    local function onTap(_, bx, by)
        if state == "paused" or state == "over" then return end
        local p = (by < HALF) and 1 or 2
        local t = nowSec()
        if state == "ready" then
            active, tturn, state = p, t, "running"
            startTicks()
        else
            if p ~= active then return end
            local left = rem[p] - (t - tturn)
            if left <= 0 then
                rem[p] = left
                flagFell(p)
                return
            end
            rem[p] = left + inc          -- increment is added when the move is finished
            active, tturn = 3 - p, t
        end
        syncUI()
    end

    local function paint(self, bb, x, y)
        local spans = { { y, HALF }, { y + HALF, BH - HALF } }
        for p = 1, 2 do
            local yy, hh = spans[p][1], spans[p][2]
            local running = (state == "running" and active == p)
            local bg = running and BLACK or ((state == "paused") and Blitbuffer.COLOR_GRAY_E or WHITE)
            bb:paintRect(x, yy, BW, hh, bg)
            if not running then bb:paintBorder(x, yy, BW, hh, 6, BLACK) end
            local hint
            if state == "ready" then hint = "tap to start"
            elseif state == "running" then hint = running and "tap here when your move is done" or "waiting"
            elseif state == "paused" then hint = "paused"
            else hint = (loser == p) and "flag fell" or "winner" end
            ctext(bb, "Player " .. p, 52, x, yy + 20, BW, 70, running, true)
            ctext(bb, fmt(remaining(p)), 230, x, yy + 90, BW, hh - 180, running, true)
            ctext(bb, hint, 40, x, yy + hh - 90, BW, 70, running, false)
        end
    end

    local function pick(i)
        pi = i
        base, inc = PRESETS[i].base, PRESETS[i].inc
        if st then pcall(function() st:saveSetting("preset", i); st:flush() end) end
        presetRoot:exit()
        reset()
    end

    local function showPresets()
        local rows = {}
        local PH = math.floor(150 * L.u)
        for i = 1, #PRESETS, 2 do
            local a, b = i, i + 1
            local pair = { { text = PRESETS[a].label, callback = function() pick(a) end } }
            if PRESETS[b] then pair[2] = { text = PRESETS[b].label, callback = function() pick(b) end } end
            rows[#rows + 1] = indent(K.row(pair, BW, PH, L.gap, 40))
        end
        rows[#rows + 1] = indent(K.row({ { text = "Cancel", callback = function() presetRoot:exit() end } }, BW, PH, L.gap, 40))
        presetRoot = K.root(L, {
            title = "Time control",
            status = K.status(L.W, L.status, 34),
            board = VerticalSpan:new{ width = L.gap },
            rows = rows,
            on_close = syncUI,
        })
        UIManager:show(presetRoot)
        presetRoot:refresh(true)
    end

    row = K.row({
        { text = "Pause", callback = togglePause },
        { text = "Reset", callback = reset },
        { text = "Presets", callback = function() if state ~= "running" then showPresets() end end },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Chess Clock", status = status,
        board = indent(K.board(BW, BH, paint, onTap)),
        rows = { indent(row) },
        on_close = function()
            stopTicks()
            pcall(function() require("ktkit").keepAwake(false) end)
            if on_close then on_close() end
        end,
    })
    syncUI()
    pcall(function() require("ktkit").keepAwake(true) end) -- a long think must not suspend the Kobo
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_chessclock", is_doc_only = false }
