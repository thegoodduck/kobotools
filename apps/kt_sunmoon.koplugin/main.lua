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

-- ===== Sun & Moon =====
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local MultiInputDialog = require("ui/widget/multiinputdialog")

-- name, latitude, longitude (east positive), standard UTC offset (hours), daylight-saving rule
local CITIES = {
    { "London, UK", 51.51, -0.13, 0, "eu" },
    { "Dublin, Ireland", 53.35, -6.26, 0, "eu" },
    { "Lisbon, Portugal", 38.72, -9.14, 0, "eu" },
    { "Paris, France", 48.86, 2.35, 1, "eu" },
    { "Berlin, Germany", 52.52, 13.41, 1, "eu" },
    { "Madrid, Spain", 40.42, -3.70, 1, "eu" },
    { "Rome, Italy", 41.90, 12.50, 1, "eu" },
    { "Stockholm, Sweden", 59.33, 18.07, 1, "eu" },
    { "Athens, Greece", 37.98, 23.73, 2, "eu" },
    { "Reykjavik, Iceland", 64.15, -21.94, 0, nil },
    { "Moscow, Russia", 55.76, 37.62, 3, nil },
    { "Istanbul, Turkey", 41.01, 28.98, 3, nil },
    { "Lagos, Nigeria", 6.52, 3.38, 1, nil },
    { "Nairobi, Kenya", -1.29, 36.82, 3, nil },
    { "Johannesburg, South Africa", -26.20, 28.05, 2, nil },
    { "Dubai, UAE", 25.20, 55.27, 4, nil },
    { "Mumbai, India", 19.08, 72.88, 5.5, nil },
    { "Delhi, India", 28.61, 77.21, 5.5, nil },
    { "Bangkok, Thailand", 13.76, 100.50, 7, nil },
    { "Singapore", 1.35, 103.82, 8, nil },
    { "Hong Kong", 22.32, 114.17, 8, nil },
    { "Beijing, China", 39.90, 116.41, 8, nil },
    { "Perth, Australia", -31.95, 115.86, 8, nil },
    { "Tokyo, Japan", 35.68, 139.69, 9, nil },
    { "Seoul, South Korea", 37.57, 126.98, 9, nil },
    { "Sydney, Australia", -33.87, 151.21, 10, "au" },
    { "Melbourne, Australia", -37.81, 144.96, 10, "au" },
    { "Auckland, New Zealand", -36.85, 174.76, 12, "nz" },
    { "Honolulu, USA", 21.31, -157.86, -10, nil },
    { "Anchorage, USA", 61.22, -149.90, -9, "us" },
    { "Vancouver, Canada", 49.28, -123.12, -8, "us" },
    { "Los Angeles, USA", 34.05, -118.24, -8, "us" },
    { "Denver, USA", 39.74, -104.99, -7, "us" },
    { "Chicago, USA", 41.88, -87.63, -6, "us" },
    { "Mexico City, Mexico", 19.43, -99.13, -6, nil },
    { "New York, USA", 40.71, -74.01, -5, "us" },
    { "Toronto, Canada", 43.65, -79.38, -5, "us" },
    { "Bogota, Colombia", 4.71, -74.07, -5, nil },
    { "Lima, Peru", -12.05, -77.04, -5, nil },
    { "Sao Paulo, Brazil", -23.55, -46.63, -3, nil },
    { "Buenos Aires, Argentina", -34.60, -58.38, -3, nil },
}

local PHASES = { "New moon", "Waxing crescent", "First quarter", "Waxing gibbous",
    "Full moon", "Waning gibbous", "Last quarter", "Waning crescent" }
local SYNODIC = 29.530588853

-- ASTRO BEGIN (pure functions, no KOReader deps; unit-tested standalone)
local PI = math.pi
local function rad(x) return x * PI / 180 end
local function deg(x) return x * 180 / PI end
local function sind(x) return math.sin(rad(x)) end
local function cosd(x) return math.cos(rad(x)) end

-- Julian day number (integer, noon UT) of a civil date, and its inverse.
local function jdnOf(y, m, d)
    local a = math.floor((14 - m) / 12)
    local yy = y + 4800 - a
    local mm = m + 12 * a - 3
    return d + math.floor((153 * mm + 2) / 5) + 365 * yy + math.floor(yy / 4)
        - math.floor(yy / 100) + math.floor(yy / 400) - 32045
end

local function civilOf(jdn)
    local a = jdn + 32044
    local b = math.floor((4 * a + 3) / 146097)
    local c = a - math.floor(146097 * b / 4)
    local d = math.floor((4 * c + 3) / 1461)
    local e = c - math.floor(1461 * d / 4)
    local m = math.floor((5 * e + 2) / 153)
    local day = e - math.floor((153 * m + 2) / 5) + 1
    local month = m + 3 - 12 * math.floor(m / 10)
    local year = 100 * b + d - 4800 + math.floor(m / 10)
    return year, month, day
end

-- weekday: 0 = Monday .. 6 = Sunday
local function weekdayOf(jdn) return jdn % 7 end

-- jdn of the n-th Sunday of a month (n = -1: the last Sunday)
local function nthSunday(y, m, n)
    if n > 0 then
        local first = jdnOf(y, m, 1)
        return first + (6 - weekdayOf(first)) % 7 + 7 * (n - 1)
    end
    local nextFirst = (m == 12) and jdnOf(y + 1, 1, 1) or jdnOf(y, m + 1, 1)
    local last = nextFirst - 1
    return last - (weekdayOf(last) - 6) % 7
end

local function mdOf(jdn)
    local _, m, d = civilOf(jdn)
    return m * 100 + d
end

-- DST as month*100+day boundaries: start, end (start > end means southern hemisphere)
local DST = {
    eu = function(y) return mdOf(nthSunday(y, 3, -1)), mdOf(nthSunday(y, 10, -1)) end,
    us = function(y) return mdOf(nthSunday(y, 3, 2)), mdOf(nthSunday(y, 11, 1)) end,
    au = function(y) return mdOf(nthSunday(y, 10, 1)), mdOf(nthSunday(y, 4, 1)) end,
    nz = function(y) return mdOf(nthSunday(y, 9, -1)), mdOf(nthSunday(y, 4, 1)) end,
}

local function dstActive(y, m, d, rule)
    local f = rule and DST[rule]
    if not f then return false end
    local s, e = f(y)
    local md = m * 100 + d
    if s < e then return md >= s and md < e end
    return md >= s or md < e
end

-- NOAA solar position: equation of time (minutes) and declination (degrees) at JD jd (UT)
local function solarAt(jd)
    local t = (jd - 2451545.0) / 36525.0
    local L0 = (280.46646 + t * (36000.76983 + t * 0.0003032)) % 360
    local M = (357.52911 + t * (35999.05029 - 0.0001537 * t)) % 360
    local Mr = rad(M)
    local e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
    local C = math.sin(Mr) * (1.914602 - t * (0.004817 + 0.000014 * t))
        + math.sin(2 * Mr) * (0.019993 - 0.000101 * t) + math.sin(3 * Mr) * 0.000289
    local trueLong = L0 + C
    local omega = 125.04 - 1934.136 * t
    local app = trueLong - 0.00569 - 0.00478 * math.sin(rad(omega))
    local eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
    local eps = eps0 + 0.00256 * math.cos(rad(omega))
    local er = rad(eps)
    local decl = deg(math.asin(math.sin(er) * math.sin(rad(app))))
    local y = math.tan(er / 2) ^ 2
    local L0r = rad(L0)
    local eqt = 4 * deg(y * math.sin(2 * L0r) - 2 * e * math.sin(Mr)
        + 4 * e * y * math.sin(Mr) * math.cos(2 * L0r) - 0.5 * y * y * math.sin(4 * L0r)
        - 1.25 * e * e * math.sin(2 * Mr))
    return eqt, decl
end

-- hour angle (degrees) of the sun's upper limb at zenith 90.833; nil plus "day"/"night" when no event
local function hourAngle(lat, dec)
    local la, de = rad(lat), rad(dec)
    local c = (math.cos(rad(90.833)) - math.sin(la) * math.sin(de)) / (math.cos(la) * math.cos(de))
    if c > 1 then return nil, "night" end
    if c < -1 then return nil, "day" end
    return deg(math.acos(c))
end

-- sunrise/sunset/solar noon in minutes after 00:00 UT of the given jdn (may be <0 or >1440)
local function sunTimes(jdn, lat, lon)
    local base = jdn - 0.5
    local eq, dec = solarAt(base + 0.5)
    local noon = 720 - 4 * lon - eq
    for _ = 1, 2 do
        eq, dec = solarAt(base + noon / 1440)
        noon = 720 - 4 * lon - eq
    end
    local H, polar = hourAngle(lat, dec)
    if not H then return { noon = noon, polar = polar } end
    local rise, set = noon - 4 * H, noon + 4 * H
    for _ = 1, 2 do
        local e1, d1 = solarAt(base + rise / 1440)
        local h1 = hourAngle(lat, d1)
        if h1 then rise = 720 - 4 * (lon + h1) - e1 end
        local e2, d2 = solarAt(base + set / 1440)
        local h2 = hourAngle(lat, d2)
        if h2 then set = 720 - 4 * (lon - h2) - e2 end
    end
    return { rise = rise, set = set, noon = noon, dayl = set - rise }
end

-- Moon: elongation E (degrees, 0 = new) and illuminated fraction k (Meeus, main terms)
local function moonAt(jd)
    local d = jd - 2451545.0
    local Mm = 134.963 + 13.064993 * d
    local D = 297.850 + 12.190749 * d
    local Ms = 357.529 + 0.98560028 * d
    local F = 93.272 + 13.229350 * d
    local E = D + 6.289 * sind(Mm) + 1.274 * sind(2 * D - Mm) + 0.658 * sind(2 * D)
        + 0.214 * sind(2 * Mm) - 2.101 * sind(Ms) - 0.020 * sind(2 * Ms) - 0.114 * sind(2 * F)
    E = E % 360
    return E, (1 - math.cos(rad(E))) / 2
end

local function phaseName(E)
    return PHASES[math.floor(((E + 22.5) % 360) / 45) + 1]
end

-- minutes after midnight -> "HH:MM" (wraps at 24 h)
local function hm(min)
    local t = math.floor(min + 0.5) % 1440
    return string.format("%02d:%02d", math.floor(t / 60), t % 60)
end
-- ASTRO END

-- text helper: align "l" (default), "r" or "c" inside a box of width w and height h
local function put(bb, s, px, x, y, o)
    local tw = TextWidget:new{ text = s, face = Font:getFace("cfont", K.fs(px)), bold = o.bold, fgcolor = BLACK }
    local sz = tw:getSize()
    local dx = 0
    if o.align == "r" then dx = (o.w or sz.w) - sz.w
    elseif o.align == "c" then dx = math.floor(((o.w or sz.w) - sz.w) / 2) end
    local dy = o.h and math.floor((o.h - sz.h) / 2) or 0
    tw:paintTo(bb, x + dx, y + dy)
    tw:free()
end

-- moon disc: lit part bright, dark part night blue (grey on b/w); side = +1 lit on the right, -1 on the left
local function drawMoon(bb, cx, cy, r, E, side)
    local ok, KK = pcall(require, "ktkit")
    local function fill(x, y, w, h, col, grey)
        if ok then KK.fill(bb, x, y, w, 1, col) else bb:paintRect(x, y, w, h, grey) end
    end
    local DARK = ok and KK.rgb(0x30, 0x38, 0x60) or nil
    local LIT = ok and KK.C.lyellow or nil
    local c = cosd(E)
    for dy = -r, r do
        local xr = math.floor(math.sqrt(r * r - dy * dy) + 0.5)
        fill(cx - xr, cy + dy, 2 * xr + 1, 1, DARK, Blitbuffer.COLOR_GRAY_4)
        local t = math.floor(c * xr + (c >= 0 and 0.5 or -0.5))
        local x0, x1
        if side > 0 then x0, x1 = t, xr else x0, x1 = -xr, -t end
        if x1 >= x0 then fill(cx + x0, cy + dy, x1 - x0 + 1, 1, LIT, WHITE) end
    end
    bb:paintCircle(cx, cy, r, BLACK, math.max(3, math.floor(r / 40)))
end

local function fmtOff(o)
    local a = math.abs(o)
    local h = math.floor(a)
    local mm = math.floor((a - h) * 60 + 0.5)
    return string.format("UTC%s%d%s", o < 0 and "-" or "+", h, mm > 0 and string.format(":%02d", mm) or "")
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sunmoon = function(on_close)
    local st = K.settings("sunmoon")
    local function cityLoc(c) return { name = c[1], lat = c[2], lon = c[3], off = c[4], rule = c[5] } end
    local loc = st and st:readSetting("loc")
    if type(loc) ~= "table" or type(loc.lat) ~= "number" then loc = cityLoc(CITIES[1]) end
    local function save()
        if st then pcall(function() st:saveSetting("loc", loc); st:flush() end) end
    end

    local now = os.date("*t")
    local todayJdn = jdnOf(now.year, now.month, now.day)
    local jdn = todayJdn
    local L = K.layout(2)
    local BW = L.W - 2 * L.side
    local BH = L.H - L.header - L.status - L.gap - 2 * (L.btn + L.gap) - L.bottom
    local status = K.status(L.W, L.status, 34)
    local data, root

    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w }
    end

    local function compute()
        local y, m, d = civilOf(jdn)
        local dst = dstActive(y, m, d, loc.rule)
        local off = loc.off + (dst and 1 or 0)
        local s = sunTimes(jdn, loc.lat, loc.lon)
        local r = { dst = dst, isToday = (jdn == todayJdn) }
        r.date = os.date("%a %d %b %Y", os.time{ year = y, month = m, day = d, hour = 12 })
        if s.polar then
            r.rise, r.set = "--:--", "--:--"
            r.dayl = (s.polar == "day") and "24h 00m" or "0h 00m"
            r.polar = (s.polar == "day") and "midnight sun" or "polar night"
        else
            r.rise = hm(s.rise + off * 60)
            r.set = hm(s.set + off * 60)
            local dl = math.max(0, math.floor(s.dayl + 0.5))
            r.dayl = string.format("%dh %02dm", math.floor(dl / 60), dl % 60)
        end
        r.noon = hm(s.noon + off * 60)
        r.E, r.k = moonAt(jdn)
        r.phase = phaseName(r.E)
        r.pct = math.floor(r.k * 100 + 0.5)
        r.age = r.E / 360 * SYNODIC
        r.wax = r.E < 180
        return r
    end

    local function update()
        data = compute()
        local extra = data.isToday and "  (today)" or ""
        if data.polar then extra = extra .. "  " .. data.polar end
        status.set(loc.name .. "   " .. data.date .. extra)
        root:refresh(false)
    end

    local function paintBoard(self, bb, x, y)
        local u = L.u
        local pad = math.floor(30 * u)
        local rowH = math.floor(98 * u)
        put(bb, "SUN", 40, x + pad, y + pad, { bold = true })
        local yy = y + pad + math.floor(70 * u)
        local rows = { { "Sunrise", data.rise }, { "Sunset", data.set },
            { "Day length", data.dayl }, { "Solar noon", data.noon } }
        for _, r in ipairs(rows) do
            put(bb, r[1], 50, x + pad, yy, {})
            put(bb, r[2], 72, x + pad, yy - 4, { bold = true, w = BW - 2 * pad, align = "r" })
            yy = yy + rowH
        end
        bb:paintRect(x + pad, yy, BW - 2 * pad, math.max(2, math.floor(3 * u)), Blitbuffer.COLOR_GRAY_5)
        local my = yy + pad
        put(bb, "MOON", 40, x + pad, my, { bold = true })
        put(bb, data.phase, 60, x + pad, my + math.floor(60 * u), { bold = true })
        put(bb, data.pct .. "% lit", 120, x + pad, my + math.floor(150 * u), { bold = true })
        put(bb, string.format("Age %.1f days", data.age), 44, x + pad, my + math.floor(330 * u), {})
        local R = math.floor(130 * u)
        local cx = x + BW - pad - R
        local cy = my + R + math.floor(20 * u)
        local side = (data.wax and 1 or -1) * ((loc.lat < 0) and -1 or 1)
        drawMoon(bb, cx, cy, R, data.E, side)
    end

    local function step(d)
        jdn = jdn + d
        update()
    end

    local function customDialog()
        local dlg
        dlg = MultiInputDialog:new{
            title = "Custom location",
            fields = {
                { description = "Latitude, -90 to 90 (north positive)", text = tostring(loc.lat), input_type = "number" },
                { description = "Longitude, -180 to 180 (east positive)", text = tostring(loc.lon), input_type = "number" },
                { description = "UTC offset in hours, e.g. 1 or -5.5 (no DST)", text = tostring(loc.off), input_type = "number" },
            },
            buttons = {
                {
                    { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                    { text = "Save", callback = function()
                        local f = dlg:getFields()
                        local la, lo, of = tonumber(f[1]), tonumber(f[2]), tonumber(f[3])
                        if not (la and lo and of) or la < -90 or la > 90 or lo < -180 or lo > 180 or of < -12 or of > 14 then
                            UIManager:show(InfoMessage:new{ text = "Enter latitude -90..90, longitude -180..180 and a UTC offset -12..14." })
                            return
                        end
                        loc = { name = string.format("Custom %.2f, %.2f", la, lo), lat = la, lon = lo, off = of }
                        UIManager:close(dlg)
                        save()
                        update()
                    end },
                },
            },
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    local function pickLocation()
        local items = {}
        for _, c in ipairs(CITIES) do
            local cc = c
            items[#items + 1] = {
                text = cc[1] .. "   " .. fmtOff(cc[4]),
                callback = function() loc = cityLoc(cc); save(); update() end,
            }
        end
        items[#items + 1] = { text = "Custom latitude / longitude...", callback = customDialog }
        local menu
        menu = Menu:new{
            title = "Choose location", item_table = items,
            width = L.W, height = L.H, items_per_page = 10,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end

    local nav = K.row({
        { text = "< Prev", callback = function() step(-1) end },
        { text = "Today", callback = function() jdn = todayJdn; update() end },
        { text = "Next >", callback = function() step(1) end },
    }, BW, L.btn, L.gap, 36)
    local acts = K.row({
        { text = "Location", callback = pickLocation },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 36)

    root = K.root(L, {
        title = "Sun & Moon", status = status,
        board = indent(K.board(BW, BH, paintBoard)),
        rows = { indent(nav), indent(acts) },
        on_close = on_close,
        on_swipe = function(dir)
            if dir == "west" then step(1) elseif dir == "east" then step(-1) end
        end,
    })
    update()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_sunmoon", is_doc_only = false }
