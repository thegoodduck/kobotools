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
-- ===== Morse code: encode, tap-keypad decode, reference chart =====
local InputDialog = require("ui/widget/inputdialog")
local TextBoxWidget = require("ui/widget/textboxwidget")

local MORSE = {
    A = ".-", B = "-...", C = "-.-.", D = "-..", E = ".", F = "..-.", G = "--.", H = "....", I = "..",
    J = ".---", K = "-.-", L = ".-..", M = "--", N = "-.", O = "---", P = ".--.", Q = "--.-", R = ".-.",
    S = "...", T = "-", U = "..-", V = "...-", W = ".--", X = "-..-", Y = "-.--", Z = "--..",
    ["0"] = "-----", ["1"] = ".----", ["2"] = "..---", ["3"] = "...--", ["4"] = "....-",
    ["5"] = ".....", ["6"] = "-....", ["7"] = "--...", ["8"] = "---..", ["9"] = "----.",
    ["."] = ".-.-.-", [","] = "--..--", ["?"] = "..--..", ["'"] = ".----.", ["!"] = "-.-.--",
    ["/"] = "-..-.", ["("] = "-.--.", [")"] = "-.--.-", ["&"] = ".-...", [":"] = "---...",
    [";"] = "-.-.-.", ["="] = "-...-", ["+"] = ".-.-.", ["-"] = "-....-", ["_"] = "..--.-",
    ['"'] = ".-..-.", ["$"] = "...-..-", ["@"] = ".--.-.",
}
local REV = {}
for ch, code in pairs(MORSE) do REV[code] = ch end

local CHART = {}
for i = 0, 25 do CHART[#CHART + 1] = string.char(65 + i) end
for i = 0, 9 do CHART[#CHART + 1] = tostring(i) end

-- text -> Morse: letters separated by a space, words by " / "
local function encode(text)
    local out, last_space = {}, true
    for ch in text:upper():gmatch(".") do
        if ch:match("%s") then
            if not last_space then out[#out + 1] = "/"; last_space = true end
        elseif MORSE[ch] then
            out[#out + 1] = MORSE[ch]
            last_space = false
        end
    end
    if out[#out] == "/" then out[#out] = nil end
    return table.concat(out, " ")
end

-- paint text blocks stacked and centred inside (x, y, w, h); parts = { {text=, px=, gap=}, ... }
local function stackText(bb, x, y, w, h, parts)
    local boxes, total = {}, 0
    for i, p in ipairs(parts) do
        local tb = TextBoxWidget:new{
            text = p.text, face = Font:getFace("cfont", K.fs(p.px)),
            width = w - 40, alignment = "center",
        }
        local gap = i > 1 and (p.gap or 0) or 0
        boxes[i] = { tb = tb, gap = gap, sz = tb:getSize() }
        total = total + gap + boxes[i].sz.h
    end
    local cy = y + math.floor((h - total) / 2)
    for _, b in ipairs(boxes) do
        cy = cy + b.gap
        b.tb:paintTo(bb, x + math.floor((w - b.sz.w) / 2), cy)
        cy = cy + b.sz.h
        b.tb:free()
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.morse = function(on_close)
    local mode, enc, dtext, dcur = "encode", "SOS", "", ""
    local root, status, L, BW, BH
    local MAXSYM = 8
    local show

    local function setStatus()
        local t
        if mode == "encode" then
            t = "Morse for your text. Tap TYPE TEXT to change it."
        elseif mode == "decode" then
            if dcur == "" then
                t = "Tap DOT / DASH, then LETTER or WORD"
            else
                t = "Pending " .. dcur .. (REV[dcur] and ("  = " .. REV[dcur]) or "  (unknown)")
            end
        else
            t = "Letters and digits. Punctuation is in Encode and Decode."
        end
        status.set(t)
    end

    local function refresh()
        setStatus()
        root:refresh()
    end

    local function commitLetter()
        if dcur ~= "" then
            dtext = dtext .. (REV[dcur] or "?")
            dcur = ""
        end
    end

    local function wordGap()
        commitLetter()
        if dtext ~= "" and dtext:sub(-1) ~= " " then dtext = dtext .. " " end
    end

    local function typeDialog()
        local d
        d = InputDialog:new{
            title = "Text to encode", input = enc, input_hint = "Type a message",
            buttons = { {
                { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
                { text = "Encode", is_enter_default = true, callback = function()
                    enc = (d:getInputText() or ""):sub(1, 160)
                    UIManager:close(d)
                    refresh()
                end },
            } },
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function paintEncode(_, bb, x, y)
        local morse = encode(enc)
        if #morse > 360 then morse = morse:sub(1, 360) .. " ..." end
        stackText(bb, x, y, BW, BH, {
            { text = enc ~= "" and enc or "(empty)", px = 44 },
            { text = morse ~= "" and morse or " ", px = 40, gap = 40 },
        })
    end

    local function paintDecode(_, bb, x, y)
        local shown = dtext
        if #shown > 180 then shown = "..." .. shown:sub(-177) end
        stackText(bb, x, y, BW, BH, {
            { text = shown ~= "" and shown or "(nothing decoded yet)", px = 64 },
        })
    end

    local function paintChart(_, bb, x, y)
        local cw, rh = math.floor(BW / 4), math.floor(BH / 9)
        local S = math.max(10, math.floor(14 * L.u))
        local G = math.max(4, math.floor(6 * L.u))
        for i, ch in ipairs(CHART) do
            local r, c = math.floor((i - 1) / 4), (i - 1) % 4
            local cx, cy = x + c * cw, y + r * rh
            local tw = K.text(ch, 46, false, true)
            local s = tw:getSize()
            tw:paintTo(bb, cx + math.floor(cw * 0.06), cy + math.floor((rh - s.h) / 2))
            local px, py = cx + math.floor(cw * 0.3), cy + math.floor((rh - S) / 2)
            local code = MORSE[ch]
            for k = 1, #code do
                local sw = code:sub(k, k) == "." and S or 2 * S
                bb:paintRect(px, py, sw, S, BLACK)
                px = px + sw + G
            end
        end
        for r = 1, 8 do
            bb:paintRect(x, y + r * rh - 1, BW, 2, Blitbuffer.COLOR_GRAY_E)
        end
    end

    local function build(m)
        mode = m
        local nrows = 3 -- fixed, so the mode bar keeps its place in every mode
        L = K.layout(nrows)
        BW, BH = L.W - 2 * L.side, L.board
        status = K.status(L.W, L.status, 34)
        setStatus()
        local paint = mode == "decode" and paintDecode or (mode == "chart" and paintChart or paintEncode)
        local function keys(specs, px)
            return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, K.row(specs, BW, L.btn, L.gap, px) }
        end
        local rows = {
            keys({
                { text = "Encode", invert = mode == "encode", callback = function() show("encode") end },
                { text = "Decode", invert = mode == "decode", callback = function() show("decode") end },
                { text = "Chart", invert = mode == "chart", callback = function() show("chart") end },
                { text = "Exit", callback = function() root:exit() end },
            }, 30),
        }
        if mode == "encode" then
            rows[#rows + 1] = keys({
                { text = "Type text", callback = typeDialog },
                { text = "Clear", callback = function() enc = ""; refresh() end },
            }, 34)
        elseif mode == "decode" then
            rows[#rows + 1] = keys({
                { text = "DOT", callback = function()
                    if #dcur < MAXSYM then dcur = dcur .. "." end
                    refresh()
                end },
                { text = "DASH", callback = function()
                    if #dcur < MAXSYM then dcur = dcur .. "-" end
                    refresh()
                end },
                { text = "BACK", callback = function()
                    if dcur ~= "" then dcur = dcur:sub(1, -2)
                    elseif dtext ~= "" then dtext = dtext:sub(1, -2) end
                    refresh()
                end },
            }, 34)
            rows[#rows + 1] = keys({
                { text = "LETTER", callback = function() commitLetter(); refresh() end },
                { text = "WORD", callback = function() wordGap(); refresh() end },
                { text = "CLEAR", callback = function() dtext, dcur = "", ""; refresh() end },
            }, 34)
        end
        return K.root(L, {
            title = "Morse", status = status, board = K.board(BW, BH, paint),
            rows = rows, on_close = on_close,
        })
    end

    show = function(m)
        if root then UIManager:close(root) end
        root = build(m)
        UIManager:show(root)
        root:refresh(true)
    end

    show("encode")
end

return WidgetContainer:extend{ name = "kt_morse", is_doc_only = false }
