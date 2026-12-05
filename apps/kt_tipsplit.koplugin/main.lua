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
            background = Blitbuffer.ColorRGB32(213, 243, 243, 0xFF),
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
        background = Blitbuffer.ColorRGB32(0, 136, 136, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Tip & Split =====
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")

local TIPS = { 0, 10, 15, 18, 20, 25 }
local MAX_PEOPLE = 50

-- state: digits = bill as typed on the number pad ("" or e.g. "84.5")
local st = { digits = "", tip = 15, people = 2, roundup = false }

local function billCents()
    if st.digits == "" then return 0 end
    return math.floor((tonumber(st.digits) or 0) * 100 + 0.5)
end

local function money(c)
    local whole = math.floor(c / 100)
    return string.format("%d.%02d", whole, c - whole * 100)
end

-- number pad: digits, "." and "DEL"; at most 7 whole digits and 2 decimals
local function press(k)
    local s = st.digits
    if k == "DEL" then
        s = s:sub(1, -2)
    elseif k == "." then
        if s:find("%.", 1) then return end
        s = (s == "") and "0." or (s .. ".")
    else
        if s:find("%.", 1) then
            local frac = s:match("%.(%d*)$")
            if #frac >= 2 then return end
            s = s .. k
        elseif s == "0" then
            s = k
        elseif #s < 7 then
            s = s .. k
        end
    end
    st.digits = s
end

-- all amounts in whole cents
local function results()
    local bill = billCents()
    local n = st.people
    local tip_c = math.floor(bill * st.tip / 100 + 0.5)
    local total_c = bill + tip_c
    local each_c
    if st.roundup then
        -- every share rounded up to the next whole currency unit
        local unit = n * 100
        each_c = math.floor((total_c + unit - 1) / unit) * 100
    else
        each_c = math.floor(total_c / n + 0.5)
    end
    return { bill = bill, tip = tip_c, total = total_c, each = each_c, extra = each_c * n - total_c }
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tipsplit = function(on_close)
    local L = K.layout(0)
    local function full() return L.W - 2 * L.side end
    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w, HorizontalSpan:new{ width = L.side } }
    end

    local current
    local showMain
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

    local function board(bh)
        local r = results()
        local bw = 3
        local iw = full() - 2 * bw - 40
        local bill = TextWidget:new{
            text = "Bill  " .. (st.digits == "" and "0.00" or money(r.bill)),
            face = Font:getFace("cfont", K.fs(56)), bold = true, max_width = full() - 20,
        }
        local body = VerticalGroup:new{ align = "center" }
        local function add(w) if #body > 0 then body[#body + 1] = VerticalSpan:new{ width = Screen:scaleBySize(8) } end body[#body + 1] = w end
        if r.bill == 0 then
            add(TextBoxWidget:new{ text = "Type the bill on the number pad below.", face = Font:getFace("cfont", K.fs(32)), width = iw, alignment = "center" })
            add(TextBoxWidget:new{ text = "Then pick the tip and the number of people.", face = Font:getFace("cfont", K.fs(32)), width = iw, alignment = "center" })
        else
            add(TextBoxWidget:new{
                text = "Each person pays " .. money(r.each) .. (st.roundup and " (rounded up)" or ""),
                face = Font:getFace("cfont", K.fs(40)), bold = true, width = iw, alignment = "center",
            })
            add(TextBoxWidget:new{ text = string.format("Tip (%d%%): %s", st.tip, money(r.tip)), face = Font:getFace("cfont", K.fs(30)), width = iw, alignment = "center" })
            add(TextBoxWidget:new{ text = "Total with tip: " .. money(r.total), face = Font:getFace("cfont", K.fs(30)), width = iw, alignment = "center" })
            if st.roundup and r.extra > 0 then
                add(TextBoxWidget:new{ text = "Rounding up adds " .. money(r.extra) .. " in total", face = Font:getFace("cfont", K.fs(30)), width = iw, alignment = "center" })
            end
        end
        local bh_bill = bill:getSize().h
        local rh = bh - bh_bill - Screen:scaleBySize(12)
        local vg = VerticalGroup:new{ align = "center" }
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = full(), h = bh_bill }, bill }
        vg[#vg + 1] = VerticalSpan:new{ width = Screen:scaleBySize(12) }
        vg[#vg + 1] = FrameContainer:new{
            bordersize = bw, padding = 0, margin = 0,
            CenterContainer:new{ dimen = Geom:new{ w = full() - 2 * bw, h = math.max(rh - 2 * bw, 60) }, body },
        }
        return CenterContainer:new{ dimen = Geom:new{ w = full(), h = bh }, vg }
    end

    showMain = function()
        local tipSpecs = {}
        for _, t in ipairs(TIPS) do
            tipSpecs[#tipSpecs + 1] = { text = t .. "%", invert = st.tip == t, callback = function()
                st.tip = t
                showMain()
            end }
        end
        local function key(k)
            return { text = k, callback = function() press(k); showMain() end }
        end
        local rows = {
            K.row(tipSpecs, full(), L.btn, L.gap, 34),
            K.row({
                { text = "-", callback = function()
                    if st.people > 1 then st.people = st.people - 1 end
                    showMain()
                end },
                { text = st.people .. (st.people == 1 and " person" or " people"), callback = function() end },
                { text = "+", callback = function()
                    if st.people < MAX_PEOPLE then st.people = st.people + 1 end
                    showMain()
                end },
                { text = "Round up: " .. (st.roundup and "ON" or "OFF"), invert = st.roundup, callback = function()
                    st.roundup = not st.roundup
                    showMain()
                end },
            }, full(), L.btn, L.gap, 32),
            K.row({ key("1"), key("2"), key("3") }, full(), 92, L.gap, 46),
            K.row({ key("4"), key("5"), key("6") }, full(), 92, L.gap, 46),
            K.row({ key("7"), key("8"), key("9") }, full(), 92, L.gap, 46),
            K.row({ key("."), key("0"), key("DEL") }, full(), 92, L.gap, 46),
            K.row({
                { text = "Clear", callback = function() st.digits = ""; showMain() end },
                { text = "Exit", callback = exitApp },
            }, full(), L.btn, L.gap, 36),
        }
        show(screen({
            title = "Tip & Split", status = "Bill, tip and number of people",
            rows = rows, on_close = exitApp,
            board = board,
        }), "ui")
    end

    showMain()
end

return WidgetContainer:extend{ name = "kt_tipsplit", is_doc_only = false }
