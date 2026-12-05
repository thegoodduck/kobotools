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

-- ===== Date Calculator =====
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local TextBoxWidget = require("ui/widget/textboxwidget")

-- ----- CORE (pure date math; tested separately) -----
-- CORE-BEGIN
-- Day numbers: 0 = 1970-01-01. Howard Hinnant's days_from_civil / civil_from_days,
-- so no os.time limits: any proleptic Gregorian year works.
local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function civilFromDays(z)
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    if m <= 2 then y = y + 1 end
    return y, m, d
end

-- 0 = Sunday .. 6 = Saturday (1970-01-01 was a Thursday)
local function weekdaySun(z) return (z + 4) % 7 end

local function daysInMonth(y, m)
    local ny, nm = y, m + 1
    if nm > 12 then ny, nm = y + 1, 1 end
    return daysFromCivil(ny, nm, 1) - daysFromCivil(y, m, 1)
end

-- ISO 8601 week-numbering year and week
local function isoWeek(z)
    local wd = weekdaySun(z)
    if wd == 0 then wd = 7 end -- Monday=1 .. Sunday=7
    local thu = z - wd + 4     -- Thursday of this ISO week
    local y = civilFromDays(thu)
    return y, math.floor((thu - daysFromCivil(y, 1, 1)) / 7) + 1
end

-- "YYYY-MM-DD" -> day number, or nil if it is not a real calendar date (years 1..9999)
local function parseDate(s)
    local y, m, d = (s or ""):match("^%s*(%d%d%d%d)%-(%d%d?)%-(%d%d?)%s*$")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if y < 1 or m < 1 or m > 12 or d < 1 or d > daysInMonth(y, m) then return nil end
    return daysFromCivil(y, m, d)
end

local function ymd(z)
    local y, m, d = civilFromDays(z)
    return string.format("%04d-%02d-%02d", y, m, d)
end

-- whole years, months and days from birth day bz to day az (az >= bz)
local function ageParts(bz, az)
    local by, bm, bd = civilFromDays(bz)
    local ay, am, ad = civilFromDays(az)
    local months = (ay - by) * 12 + (am - bm)
    if ad < bd then months = months - 1 end
    -- anchor = birth date + that many months (day clamped to the month length)
    local tot = by * 12 + (bm - 1) + months
    local Y = math.floor(tot / 12)
    local M = tot - Y * 12 + 1
    local anchor = daysFromCivil(Y, M, math.min(bd, daysInMonth(Y, M)))
    return math.floor(months / 12), months % 12, az - anchor
end
-- CORE-END
-- ----- end CORE -----

local WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local function wdName(z) return WEEKDAYS[weekdaySun(z) + 1] end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

local today = os.date("*t")
local TODAY = string.format("%04d-%02d-%02d", today.year, today.month, today.day)
local MAX_DAYS = 3650000 -- about 10,000 years, keeps numbers sane

local MODES = {
    { id = "between", label = "Days between" },
    { id = "addsub", label = "Add / subtract" },
    { id = "weekday", label = "Weekday" },
    { id = "isoweek", label = "ISO week" },
    { id = "age", label = "Age" },
}
local MODE = {}
for _, m in ipairs(MODES) do MODE[m.id] = m end

-- fields per mode: kind = "date" | "int" | "toggle"
local FIELDS = {
    between = { { key = "a", label = "From", kind = "date" }, { key = "b", label = "To", kind = "date" } },
    addsub = {
        { key = "d", label = "Start", kind = "date" },
        { key = "n", label = "Days", kind = "int" },
        { key = "dir", label = "Direction", kind = "toggle", opts = { "Add", "Subtract" } },
    },
    weekday = { { key = "d", label = "Date", kind = "date" } },
    isoweek = { { key = "d", label = "Date", kind = "date" } },
    age = { { key = "b", label = "Born", kind = "date" }, { key = "d", label = "On date", kind = "date" } },
}

local vals = {
    between = { a = TODAY, b = TODAY },
    addsub = { d = TODAY, n = "30", dir = 1 },
    weekday = { d = TODAY },
    isoweek = { d = TODAY },
    age = { b = "1990-01-01", d = TODAY },
}

-- returns result {head=, lines={...}} or nil, error text
local function compute(id, v)
    if id == "between" then
        local a, b = parseDate(v.a), parseDate(v.b)
        if not a or not b then return nil, "Enter both dates as YYYY-MM-DD." end
        local n = b - a
        local sub = n == 0 and "Same day" or (n > 0 and "To is after From" or "To is before From")
        local w, dd = math.floor(math.abs(n) / 7), math.abs(n) % 7
        return {
            head = plural(math.abs(n), "day"),
            lines = { sub, string.format("%d weeks and %d days", w, dd),
                v.a .. " (" .. wdName(a) .. ")  to  " .. v.b .. " (" .. wdName(b) .. ")" },
        }
    elseif id == "addsub" then
        local d, n = parseDate(v.d), tonumber(v.n)
        if not d or not n or n ~= math.floor(n) then return nil, "Enter a start date and a whole number of days." end
        if math.abs(n) > MAX_DAYS then return nil, "Use at most " .. MAX_DAYS .. " days." end
        local sign = v.dir == 2 and -1 or 1
        local r = d + sign * n
        local y = civilFromDays(r)
        if y < 1 or y > 9999 then return nil, "Result is outside years 1 to 9999." end
        return {
            head = ymd(r),
            lines = { wdName(r),
                (sign > 0 and "Added " or "Subtracted ") .. plural(math.floor(math.abs(n)), "day") .. " from " .. v.d },
        }
    elseif id == "weekday" then
        local d = parseDate(v.d)
        if not d then return nil, "Enter the date as YYYY-MM-DD." end
        local y = civilFromDays(d)
        local doy = d - daysFromCivil(y, 1, 1) + 1
        local ylen = daysFromCivil(y + 1, 1, 1) - daysFromCivil(y, 1, 1)
        return {
            head = wdName(d),
            lines = { ymd(d), string.format("Day %d of %d in %d", doy, ylen, y) },
        }
    elseif id == "isoweek" then
        local d = parseDate(v.d)
        if not d then return nil, "Enter the date as YYYY-MM-DD." end
        local wy, wk = isoWeek(d)
        local wd = weekdaySun(d)
        if wd == 0 then wd = 7 end
        local mon = d - (wd - 1)
        return {
            head = string.format("%04d-W%02d", wy, wk),
            lines = { string.format("Week %d of ISO year %d", wk, wy),
                "Mon " .. ymd(mon) .. "  to  Sun " .. ymd(mon + 6) },
        }
    elseif id == "age" then
        local b, d = parseDate(v.b), parseDate(v.d)
        if not b or not d then return nil, "Enter both dates as YYYY-MM-DD." end
        if d < b then return nil, "The 'On date' must be after the birth date." end
        local y, m, dd = ageParts(b, d)
        return {
            head = plural(y, "year") .. ", " .. plural(m, "month"),
            lines = { plural(dd, "day") .. " (counting from the last monthly anniversary)",
                string.format("Total: %d days, about %d weeks", d - b, math.floor((d - b) / 7)) },
        }
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.datecalc = function(on_close)
    local L = K.layout(0)
    local function full() return L.W - 2 * L.side end
    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w, HorizontalSpan:new{ width = L.side } }
    end

    local current
    local showMain, showMode
    local function exitApp()
        if current then UIManager:close(current) end
        current = nil
        on_close()
    end
    local function show(w, mode)
        if current then UIManager:close(current) end
        current = w
        UIManager:show(w)
        UIManager:setDirty(w, mode or "ui")
    end
    local function screen(o)
        local status = K.status(L.W, L.status, 36)
        status.set(o.status or " ")
        local rows, used = {}, 0
        for i, r in ipairs(o.rows) do
            rows[i] = indent(r)
            used = used + rows[i]:getSize().h + L.gap
        end
        local bh = L.H - L.header - L.status - L.gap - used
        return K.root(L, {
            title = o.title, status = status, board = o.board(bh), rows = rows,
            on_close = o.on_close or exitApp,
        })
    end

    -- result panel: bold headline and detail lines, centred in a bordered box
    local function resultBoard(bh, res, err)
        local bw = 3
        local iw = full() - 2 * bw - 40
        local vg = VerticalGroup:new{ align = "center" }
        if err then
            vg[#vg + 1] = TextBoxWidget:new{ text = err, face = Font:getFace("cfont", K.fs(38)), width = iw, alignment = "center" }
        else
            vg[#vg + 1] = TextBoxWidget:new{ text = res.head, face = Font:getFace("cfont", K.fs(60)), bold = true, width = iw, alignment = "center" }
            for _, line in ipairs(res.lines) do
                vg[#vg + 1] = VerticalSpan:new{ width = Screen:scaleBySize(16) }
                vg[#vg + 1] = TextBoxWidget:new{ text = line, face = Font:getFace("cfont", K.fs(32)), width = iw, alignment = "center" }
            end
        end
        return FrameContainer:new{
            bordersize = bw, padding = 0, margin = 0,
            CenterContainer:new{ dimen = Geom:new{ w = full() - 2 * bw, h = bh - 2 * bw }, vg },
        }
    end

    local function editField(id, f)
        local v = vals[id]
        if f.kind == "toggle" then
            v[f.key] = v[f.key] % #f.opts + 1
            return showMode(id)
        end
        local d
        local buttons = {
            { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
        }
        if f.kind == "date" then
            buttons[#buttons + 1] = { text = "Today", callback = function() d:setInputText(TODAY) end }
        end
        buttons[#buttons + 1] = { text = "OK", is_enter_default = true, callback = function()
            local txt = (d:getInputText() or ""):match("^%s*(.-)%s*$")
            if txt == "" then -- blank keeps the current value
                UIManager:close(d)
                return showMode(id)
            end
            if f.kind == "date" then
                local z = parseDate(txt)
                if not z then
                    UIManager:show(InfoMessage:new{ text = "Use the format YYYY-MM-DD,\nfor example " .. TODAY })
                    return
                end
                v[f.key] = ymd(z)
            else
                local n = tonumber(txt)
                if not n or n ~= math.floor(n) or math.abs(n) > MAX_DAYS then
                    UIManager:show(InfoMessage:new{ text = "Enter a whole number of days (up to " .. MAX_DAYS .. ")." })
                    return
                end
                v[f.key] = tostring(math.floor(n))
            end
            UIManager:close(d)
            showMode(id)
        end }
        d = InputDialog:new{
            title = f.label,
            input = "",
            input_hint = (f.kind == "date" and "YYYY-MM-DD" or "number of days") .. "  (now " .. v[f.key] .. ")",
            input_type = f.kind == "int" and "number" or nil,
            buttons = { buttons },
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    showMode = function(id)
        local v = vals[id]
        local rows = {}
        for _, f in ipairs(FIELDS[id]) do
            local text
            if f.kind == "toggle" then
                text = f.label .. ": " .. f.opts[v[f.key]]
            else
                text = f.label .. ": " .. v[f.key]
            end
            rows[#rows + 1] = K.row({ { text = text, callback = function() editField(id, f) end } },
                full(), L.btn, L.gap, 36)
        end
        rows[#rows + 1] = K.row({
            { text = "Back", callback = function() showMain() end },
            { text = "Exit", callback = exitApp },
        }, full(), L.btn, L.gap, 36)
        local res, err = compute(id, v)
        show(screen({
            title = MODE[id].label, status = "Tap a field to change it",
            rows = rows, on_close = function() showMain() end,
            board = function(bh) return resultBoard(bh, res, err) end,
        }), "ui")
    end

    showMain = function()
        local hint = TextBoxWidget:new{
            text = "Calculate with calendar dates typed as YYYY-MM-DD. "
                .. "Works for any year from 1 to 9999, with no clock limits.",
            face = Font:getFace("cfont", K.fs(36)), width = full(), alignment = "center",
        }
        local function btn(id) return { text = MODE[id].label, callback = function() showMode(id) end } end
        show(screen({
            title = "Date Calculator", status = "What do you want to work out?",
            board = function(bh) return CenterContainer:new{ dimen = Geom:new{ w = L.W, h = bh }, hint } end,
            rows = {
                K.row({ btn("between"), btn("addsub"), btn("weekday") }, full(), L.btn, L.gap, 32),
                K.row({ btn("isoweek"), btn("age"), { text = "Exit", callback = exitApp } }, full(), L.btn, L.gap, 32),
            },
        }), "full")
    end

    showMain()
end

return WidgetContainer:extend{ name = "kt_datecalc", is_doc_only = false }
