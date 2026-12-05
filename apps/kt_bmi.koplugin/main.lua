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

-- ===== Health Calculators =====
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local TextBoxWidget = require("ui/widget/textboxwidget")

local DISCLAIMER = "For general information only. These are estimates, not medical advice. "
    .. "Talk to a doctor or nurse about your health."
local LB_PER_KG = 2.20462
local CM_PER_IN = 2.54

local MODES = {
    { id = "bmi", label = "BMI" },
    { id = "bmr", label = "BMR" },
    { id = "water", label = "Water" },
}
local MODE = {}
for _, m in ipairs(MODES) do MODE[m.id] = m end

-- Shared inputs. units: 1 = metric (kg, cm), 2 = imperial (lb, in). sex: 1 = male, 2 = female.
local st = { mode = "bmi", units = 1, sex = 1, age = "35", weight = "70", height = "175" }

-- which inputs each mode shows
local FIELDS = {
    bmi = { "units", "weight", "height" },
    bmr = { "units", "sex", "age", "weight", "height" },
    water = { "units", "weight" },
}

local RANGE = {
    weight = { [1] = { 20, 400 }, [2] = { 44, 880 } },
    height = { [1] = { 50, 250 }, [2] = { 20, 100 } },
    age = { 5, 120 },
}

-- convert the stored numbers when the user switches units, so the same person stays the same
local function setUnits(u)
    if u == st.units then return end
    local w, h = tonumber(st.weight), tonumber(st.height)
    if u == 2 then
        if w then st.weight = string.format("%.1f", w * LB_PER_KG) end
        if h then st.height = string.format("%.1f", h / CM_PER_IN) end
    else
        if w then st.weight = string.format("%.1f", w / LB_PER_KG) end
        if h then st.height = string.format("%.1f", h * CM_PER_IN) end
    end
    st.units = u
end

local function kg()
    local w = tonumber(st.weight) or 0
    return st.units == 2 and w / LB_PER_KG or w
end
local function cm()
    local h = tonumber(st.height) or 0
    return st.units == 2 and h * CM_PER_IN or h
end
local function wtText(x) -- kilograms -> display units
    return st.units == 2 and string.format("%.1f lb", x * LB_PER_KG) or string.format("%.1f kg", x)
end

-- returns result {head=, lines={...}} or nil, error text
local function compute(id)
    local w, h = kg(), cm()
    if w <= 0 or h <= 0 then return nil, "Enter your weight and height." end
    if id == "bmi" then
        local m = h / 100
        local bmi = w / (m * m)
        local cat
        if bmi < 18.5 then cat = "Underweight"
        elseif bmi < 25 then cat = "Healthy weight"
        elseif bmi < 30 then cat = "Overweight"
        else cat = "Obese" end
        return {
            head = string.format("BMI %.1f", bmi),
            lines = {
                cat,
                "Healthy weight range for your height: " .. wtText(18.5 * m * m) .. " to " .. wtText(24.9 * m * m),
                "Categories: under 18.5, healthy 18.5-24.9, overweight 25-29.9, obese 30 and over",
            },
        }
    elseif id == "bmr" then
        local age = tonumber(st.age) or 0
        local male = st.sex == 1
        local bmr = 10 * w + 6.25 * h - 5 * age + (male and 5 or -161)
        return {
            head = string.format("%d kcal a day", math.floor(bmr + 0.5)),
            lines = {
                "Basal metabolic rate (Mifflin-St Jeor): energy at rest",
                string.format("About %d kcal a day if you are mostly inactive (x1.2)", math.floor(bmr * 1.2 + 0.5)),
            },
        }
    elseif id == "water" then
        local litres = w * 0.035
        return {
            head = string.format("%.1f litres a day", litres),
            lines = {
                "About 35 ml per kg of body weight",
                string.format("Roughly %d glasses of 250 ml. Drink more when active or in heat.", math.ceil(litres / 0.25)),
            },
        }
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bmi = function(on_close)
    local L = K.layout(0)
    local function full() return L.W - 2 * L.side end
    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w, HorizontalSpan:new{ width = L.side } }
    end

    local current
    local showMode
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

    local function modeRow()
        local specs = {}
        for _, m in ipairs(MODES) do
            specs[#specs + 1] = { text = m.label, invert = st.mode == m.id, callback = function()
                st.mode = m.id
                showMode()
            end }
        end
        return K.row(specs, full(), L.btn, L.gap, 38)
    end

    local function fieldRow(name)
        if name == "units" then
            return K.row({ { text = "Units: " .. (st.units == 1 and "Metric (kg, cm)" or "Imperial (lb, in)"),
                callback = function() setUnits(st.units == 1 and 2 or 1); showMode() end } }, full(), L.btn, L.gap, 34)
        elseif name == "sex" then
            return K.row({ { text = "Sex: " .. (st.sex == 1 and "Male" or "Female"),
                callback = function() st.sex = st.sex == 1 and 2 or 1; showMode() end } }, full(), L.btn, L.gap, 34)
        end
        local label, value, key, unit
        if name == "age" then label, value, key, unit = "Age", st.age, "age", "years"
        elseif name == "weight" then label, value, key, unit = "Weight", st.weight, "weight", st.units == 1 and "kg" or "lb"
        else label, value, key, unit = "Height", st.height, "height", st.units == 1 and "cm" or "in" end
        return K.row({ { text = label .. ": " .. value .. " " .. unit, callback = function()
            local d
            d = InputDialog:new{
                title = label .. " (" .. unit .. ")", input = "", input_hint = "number (now " .. value .. ")",
                input_type = "number",
                buttons = { {
                    { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
                    { text = "OK", is_enter_default = true, callback = function()
                        local typed = (d:getInputText() or ""):match("^%s*(.-)%s*$")
                        if typed == "" then -- blank keeps the current value
                            UIManager:close(d)
                            return showMode()
                        end
                        local n = tonumber(typed)
                        local r = key == "age" and RANGE.age or RANGE[key][st.units]
                        if not n or n < r[1] or n > r[2] or (key == "age" and n ~= math.floor(n)) then
                            UIManager:show(InfoMessage:new{ text = string.format("Enter a %snumber from %d to %d.",
                                key == "age" and "whole " or "", r[1], r[2]) })
                            return
                        end
                        st[key] = key == "age" and tostring(math.floor(n)) or string.format("%g", n)
                        UIManager:close(d)
                        showMode()
                    end },
                } },
            }
            UIManager:show(d)
            d:onShowKeyboard()
        end } }, full(), L.btn, L.gap, 34)
    end

    showMode = function()
        local rows = {}
        for _, f in ipairs(FIELDS[st.mode]) do rows[#rows + 1] = fieldRow(f) end
        rows[#rows + 1] = K.row({ { text = "Exit", callback = exitApp } }, full(), L.btn, L.gap, 36)
        local res, err = compute(st.mode)
        show(screen({
            title = "Health Calculators", status = MODE[st.mode].label .. " calculator",
            rows = rows, on_close = exitApp,
            board = function(bh)
                local disc = TextBoxWidget:new{
                    text = DISCLAIMER, face = Font:getFace("cfont", K.fs(26)), width = full(), alignment = "center",
                    fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                }
                local mrow = modeRow()
                local rh = bh - mrow:getSize().h - disc:getSize().h - 2 * L.gap
                local vg = VerticalGroup:new{ align = "center" }
                vg[#vg + 1] = mrow
                vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
                local bw = 3
                local iw = full() - 2 * bw - 40
                local inner = VerticalGroup:new{ align = "center" }
                if err then
                    inner[#inner + 1] = TextBoxWidget:new{ text = err, face = Font:getFace("cfont", K.fs(38)), width = iw, alignment = "center" }
                else
                    inner[#inner + 1] = TextBoxWidget:new{ text = res.head, face = Font:getFace("cfont", K.fs(60)), bold = true, width = iw, alignment = "center" }
                    for _, line in ipairs(res.lines) do
                        inner[#inner + 1] = VerticalSpan:new{ width = Screen:scaleBySize(14) }
                        inner[#inner + 1] = TextBoxWidget:new{ text = line, face = Font:getFace("cfont", K.fs(30)), width = iw, alignment = "center" }
                    end
                end
                vg[#vg + 1] = FrameContainer:new{
                    bordersize = bw, padding = 0, margin = 0,
                    CenterContainer:new{ dimen = Geom:new{ w = full() - 2 * bw, h = math.max(rh - 2 * bw, 80) }, inner },
                }
                vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
                vg[#vg + 1] = disc
                return vg
            end,
        }), "ui")
    end

    showMode()
end

return WidgetContainer:extend{ name = "kt_bmi", is_doc_only = false }
