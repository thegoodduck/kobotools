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
            background = Blitbuffer.ColorRGB32(221, 245, 221, 0xFF),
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
        background = Blitbuffer.ColorRGB32(32, 144, 48, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== World clock: 8 default cities, add/remove from a built-in list of 40 =====
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")

-- name, UTC offset in minutes (standard time), DST rule: "EU", "US" or "" (none)
local function C(name, off, rule) return { name = name, off = off, rule = rule or "" } end
local CITIES = {
    C("London", 0, "EU"), C("Dublin", 0, "EU"), C("Lisbon", 0, "EU"), C("Reykjavik", 0),
    C("Paris", 60, "EU"), C("Berlin", 60, "EU"), C("Madrid", 60, "EU"), C("Rome", 60, "EU"),
    C("Amsterdam", 60, "EU"), C("Stockholm", 60, "EU"), C("Warsaw", 60, "EU"), C("Lagos", 60),
    C("Athens", 120, "EU"), C("Helsinki", 120, "EU"), C("Kyiv", 120, "EU"), C("Johannesburg", 120),
    C("Istanbul", 180), C("Moscow", 180), C("Nairobi", 180), C("Dubai", 240),
    C("Karachi", 300), C("Mumbai", 330), C("Dhaka", 360), C("Bangkok", 420),
    C("Beijing", 480), C("Singapore", 480), C("Tokyo", 540), C("Seoul", 540),
    C("New York", -300, "US"), C("Toronto", -300, "US"), C("Chicago", -360, "US"), C("Denver", -420, "US"),
    C("Los Angeles", -480, "US"), C("Vancouver", -480, "US"), C("Anchorage", -540, "US"), C("Honolulu", -600),
    C("Sao Paulo", -180), C("Buenos Aires", -180), C("Bogota", -300), C("Mexico City", -360),
}
local BYNAME = {}
for _, c in ipairs(CITIES) do BYNAME[c.name] = c end
local DEFAULT = { "London", "Paris", "New York", "Chicago", "Los Angeles", "Dubai", "Mumbai", "Tokyo" }
local MAXC = 10
local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }

-- Days since 1970-01-01 for a proleptic Gregorian date (Howard Hinnant's algorithm).
local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

-- day number of the n-th Sunday of a month (weekday of day z: (z + 4) % 7, 0 = Sunday)
local function nthSunday(y, m, n)
    local z1 = daysFromCivil(y, m, 1)
    return z1 + (7 - (z1 + 4) % 7) % 7 + 7 * (n - 1)
end

local function lastSunday(y, m)
    local ny, nm = y, m + 1
    if nm > 12 then ny, nm = y + 1, 1 end
    local zl = daysFromCivil(ny, nm, 1) - 1
    return zl - (zl + 4) % 7
end

-- local wall-clock table for a city at epoch time `now`, plus whether DST is active.
-- All arithmetic is in UTC, so the device's own timezone setting does not matter.
local function localTime(c, now)
    local y = os.date("!*t", now).year
    local dst = false
    if c.rule == "EU" then
        -- last Sunday of March 01:00 UTC  ->  last Sunday of October 01:00 UTC
        dst = now >= lastSunday(y, 3) * 86400 + 3600 and now < lastSunday(y, 10) * 86400 + 3600
    elseif c.rule == "US" then
        -- 2nd Sunday of March 02:00 local standard  ->  1st Sunday of November 02:00 local daylight
        local std = c.off * 60
        dst = now >= nthSunday(y, 3, 2) * 86400 + 7200 - std
            and now < nthSunday(y, 11, 1) * 86400 + 7200 - std - 3600
    end
    local t = os.date("!*t", now + c.off * 60 + (dst and 3600 or 0))
    return t, dst
end

local function fmtOff(mins)
    local a = math.abs(mins)
    local h, m = math.floor(a / 60), a % 60
    local sign = mins < 0 and "-" or "+"
    if m == 0 then return string.format("UTC%s%d", sign, h) end
    return string.format("UTC%s%d:%02d", sign, h, m)
end

-- draw one line of text; align "left" | "right" | "center" inside the box (x, y, w, h)
local function put(bb, text, px, bold, x, y, w, h, align, maxw)
    local tw = TextWidget:new{ text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold, max_width = maxw }
    local s = tw:getSize()
    local dx = 0
    if align == "right" then dx = w - s.w elseif align == "center" then dx = math.floor((w - s.w) / 2) end
    tw:paintTo(bb, x + dx, y + math.floor((h - s.h) / 2))
    tw:free()
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.worldclock = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("worldclock")
    local names = {}
    local saved = st and st:readSetting("cities")
    if type(saved) == "table" then
        for _, n in ipairs(saved) do
            if BYNAME[n] and #names < MAXC then names[#names + 1] = n end
        end
    end
    if #names == 0 then
        for _, n in ipairs(DEFAULT) do names[#names + 1] = n end
    end

    local function saveNames()
        if not st then return end
        pcall(function()
            st:saveSetting("cities", names)
            st:flush()
        end)
    end

    local L = K.layout(1)
    local BW = L.W - 2 * L.side
    -- full-height list: K.layout caps the board at the screen width, so compute it here
    local BH = L.H - L.header - L.status - L.gap - (L.btn + L.gap) - L.bottom
    local ROWH = math.floor(BH / MAXC)
    local root
    local busy = false
    local status = K.status(L.W, L.status, 34)
    status.set("Local time, refreshed every 30 s. Tap X to remove a city.")

    local function inList(n)
        for _, v in ipairs(names) do
            if v == n then return true end
        end
        return false
    end

    local function paint(_, bb, x, y)
        local now = os.time()
        for i, n in ipairs(names) do
            local c = BYNAME[n]
            local ry = y + (i - 1) * ROWH
            local t, dst = localTime(c, now)
            put(bb, c.name, 46, true, x + 36, ry + 10, 560, 50, "left", 560)
            put(bb, fmtOff(c.off + (dst and 60 or 0)) .. (dst and "  DST" or ""), 26, false,
                x + 36, ry + 58, 560, 36, "left", 560)
            put(bb, DAYS[t.wday], 30, false, x + BW - 420, ry, 130, ROWH - 6, "right")
            put(bb, string.format("%02d:%02d", t.hour, t.min), 60, true,
                x + BW - 270, ry, 150, ROWH - 6, "right")
            bb:paintBorder(x + BW - 96, ry + math.floor((ROWH - 80) / 2), 80, 80, 4, BLACK)
            put(bb, "X", 40, true, x + BW - 96, ry + math.floor((ROWH - 80) / 2), 80, 80, "center")
            bb:paintRect(x + 36, ry + ROWH - 2, BW - 72, 2, Blitbuffer.COLOR_GRAY_5)
        end
        if #names == 0 then
            put(bb, "No cities. Tap ADD CITY.", 40, false, x, y, BW, 100, "center")
        end
    end

    local function removeCity(i)
        table.remove(names, i)
        saveNames()
        root:refresh(true)
    end

    local function onTap(_, bx, by)
        local i = math.floor(by / ROWH) + 1
        local n = names[i]
        if not n or bx < BW - 150 then return end
        UIManager:show(ConfirmBox:new{
            text = "Remove " .. n .. " from the list?", ok_text = "Remove",
            ok_callback = function() removeCity(i) end,
        })
    end

    local function addCity(n)
        names[#names + 1] = n
        saveNames()
        root:refresh(true)
    end

    local function openPicker()
        if #names >= MAXC then
            UIManager:show(InfoMessage:new{ text = "Up to " .. MAXC .. " cities. Remove one first." })
            return
        end
        local items, m = {}, nil
        for _, c in ipairs(CITIES) do
            if not inList(c.name) then
                local label = c.name .. "   " .. fmtOff(c.off) .. (c.rule ~= "" and ("  " .. c.rule .. " DST") or "")
                items[#items + 1] = { text = label, callback = function()
                    UIManager:close(m)
                    addCity(c.name)
                end }
            end
        end
        busy = true
        m = Menu:new{
            title = "Add a city", item_table = items,
            covers_fullscreen = true, width = L.W, height = L.H,
            close_callback = function() busy = false end,
        }
        UIManager:show(m)
    end

    local function tick()
        if not busy and root then root:refresh() end
        UIManager:scheduleIn(30, tick)
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row = K.row({
        { text = "Add city", callback = openPicker },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "World Clock", status = status,
        board = K.board(BW, BH, paint, onTap),
        rows = { indent(row) }, on_close = on_close,
    })
    local origExit = root.exit
    function root:exit()
        UIManager:unschedule(tick)
        origExit(self)
    end
    UIManager:show(root)
    root:refresh(true)
    UIManager:scheduleIn(30, tick)
end

return WidgetContainer:extend{ name = "kt_worldclock", is_doc_only = false }
