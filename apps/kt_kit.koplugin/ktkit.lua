-- kobotools shared colour UI kit. Use lazily inside an app function:
--   local K = require("ktkit")
-- (all plugin dirs are on package.path once plugins have loaded).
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
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local lfs = require("libs/libkoreader-lfs")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
K.BLACK, K.WHITE = BLACK, WHITE
K.GRAY = Blitbuffer.COLOR_GRAY
K.LIGHT = Blitbuffer.COLOR_LIGHT_GRAY
K.DARK = Blitbuffer.COLOR_DARK_GRAY
K.GRAY_E = Blitbuffer.COLOR_GRAY_E

-- ---------------------------------------------------------------- colour
-- Black & white panels (Clara 2E etc.): colours become contrast-stretched greys (Color8),
-- so saturated colours stay dark enough to read on white and pale tints stay visibly grey.
-- Auto-detected from the device; KT_BW=1 forces it (testing on the PC).
K.bw = os.getenv("KT_BW") == "1"
if not K.bw then
    local okd, Device = pcall(require, "device")
    if okd and Device and Device.hasColorScreen and not Device:hasColorScreen() then K.bw = true end
end
if K.bw then
    function K.rgb(r, g, b)
        local L = math.floor(0.299 * r + 0.587 * g + 0.114 * b + 0.5)
        local v
        local sat = math.max(r, g, b) - math.min(r, g, b)
        if L >= 0xB0 and sat < 0x60 then v = 0xC8 + math.floor((L - 0xB0) * 0x2C / 0x4F)  -- tints: 0xC8..0xF4
        else v = math.floor(math.min(L, 0xB0) * 0x98 / 0xB0) end                          -- strong: 0x00..0x98
        return Blitbuffer.Color8(v)
    end
else
    function K.rgb(r, g, b) return Blitbuffer.ColorRGB32(r, g, b, 0xFF) end
end
-- Kaleido colour is muted, so the palette is saturated; light variants are for backgrounds.
K.C = {
    red = K.rgb(0xE0, 0x20, 0x20), orange = K.rgb(0xF0, 0x80, 0x10), yellow = K.rgb(0xF5, 0xD0, 0x00),
    green = K.rgb(0x20, 0xA0, 0x30), teal = K.rgb(0x00, 0x99, 0x99), blue = K.rgb(0x20, 0x50, 0xD0),
    navy = K.rgb(0x10, 0x20, 0x70), purple = K.rgb(0x80, 0x30, 0xC0), pink = K.rgb(0xE0, 0x40, 0x90),
    brown = K.rgb(0x8B, 0x50, 0x20), lime = K.rgb(0x90, 0xD0, 0x20), cyan = K.rgb(0x10, 0xB0, 0xE0),
    lred = K.rgb(0xFF, 0xC0, 0xC0), lorange = K.rgb(0xFF, 0xDD, 0xB0), lyellow = K.rgb(0xFF, 0xF3, 0xA0),
    lgreen = K.rgb(0xC0, 0xF0, 0xC0), lteal = K.rgb(0xB0, 0xEE, 0xEE), lblue = K.rgb(0xC0, 0xD4, 0xFF),
    lpurple = K.rgb(0xE0, 0xC8, 0xFF), lpink = K.rgb(0xFF, 0xCC, 0xE6), lbrown = K.rgb(0xE8, 0xD0, 0xB0),
    felt = K.rgb(0x10, 0x70, 0x30), wood = K.rgb(0xD8, 0xA8, 0x60), sky = K.rgb(0x90, 0xC8, 0xF0),
}
-- ordered list for "colour N" pieces
K.SEQ = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.purple, K.C.orange, K.C.teal, K.C.pink, K.C.brown, K.C.lime, K.C.navy, K.C.cyan }
K.LSEQ = { K.C.lred, K.C.lblue, K.C.lgreen, K.C.lyellow, K.C.lpurple, K.C.lorange, K.C.lteal, K.C.lpink, K.C.lbrown }
-- category accent colours (header bands)
K.CAT = { Games = K.C.red, Tools = K.C.teal, Productivity = K.C.blue, Network = K.C.purple, Creative = K.C.orange }

-- ---------------------------------------------------------------- colour-aware primitives
-- KOReader's paintRect/paintCircle/colorblitFrom reduce colours to grey; these keep RGB.
local isC8 = Blitbuffer.isColor8
local function fill(bb, x, y, w, h, c)
    if w <= 0 or h <= 0 then return end
    c = c or BLACK
    if isC8(c) then bb:paintRect(x, y, w, h, c) else bb:paintRectRGB32(x, y, w, h, c) end
end
K.fill = fill
function K.border(bb, x, y, w, h, t, c, r)
    c = c or BLACK
    if isC8(c) then bb:paintBorder(x, y, w, h, t, c, r) else bb:paintBorderRGB32(x, y, w, h, t, c, r) end
end
function K.rrect(bb, x, y, w, h, c, r)
    c = c or BLACK
    if isC8(c) then bb:paintRoundedRect(x, y, w, h, c, r) else bb:paintRoundedRectRGB32(x, y, w, h, c, r) end
end
-- filled circle, or ring of thickness t
function K.circle(bb, cx, cy, r, c, t)
    cx, cy, r = math.floor(cx), math.floor(cy), math.floor(r)
    if r <= 0 then return end
    local ri = t and (r - t) or -1
    for dy = -r, r do
        local xo = math.floor(math.sqrt(r * r - dy * dy) + 0.5)
        if ri > 0 and math.abs(dy) < ri then
            local xi = math.floor(math.sqrt(ri * ri - dy * dy) + 0.5)
            fill(bb, cx - xo, cy + dy, xo - xi, 1, c)
            fill(bb, cx + xi, cy + dy, xo - xi + 1, 1, c)
        else
            fill(bb, cx - xo, cy + dy, 2 * xo + 1, 1, c)
        end
    end
end

-- ---------------------------------------------------------------- text
local RenderText = require("ui/rendertext")
-- TextWidget that paints in real colour when fgcolor is RGB
local ColorText = TextWidget:extend{}
function ColorText:paintTo(bb, x, y)
    if isC8(self.fgcolor) then return TextWidget.paintTo(self, bb, x, y) end
    self:updateSize()
    if self._is_empty then return end
    if not self.use_xtext then
        RenderText:renderUtf8Text(bb, x, y + self._baseline_h, self.face, self._text_to_draw, true, self.bold, self.fgcolor, self._length)
        return
    end
    if not self._xshaping then
        self._xshaping = self._xtext:shapeLine(self._shape_start, self._shape_end, self._shape_idx_to_substitute_with_ellipsis)
    end
    local text_width = bb:getWidth() - x
    if self.max_width and self.max_width < text_width then text_width = self.max_width end
    local pen_x = 0
    local baseline = self.forced_baseline or self._baseline_h
    for _, xglyph in ipairs(self._xshaping) do
        if pen_x >= text_width then break end
        local face = self.face.getFallbackFont(xglyph.font_num)
        local glyph = RenderText:getGlyphByIndex(face, xglyph.glyph, self.bold)
        bb:colorblitFromRGB32(glyph.bb, x + pen_x + glyph.l + xglyph.x_offset, y + baseline - glyph.t - xglyph.y_offset,
            0, 0, glyph.bb:getWidth(), glyph.bb:getHeight(), self.fgcolor)
        pen_x = pen_x + xglyph.x_advance
    end
end
K.ColorText = ColorText

function K.fs(px) return px / (Screen:scaleBySize(100) / 100) end
local tcache, tcount = {}, 0
function K.text(text, px, color, bold, face)
    text = tostring(text)
    if type(color) == "boolean" then color = color and WHITE or nil end
    local key = text .. "|" .. px .. "|" .. tostring(color) .. "|" .. (bold and 1 or 0) .. "|" .. (face or "")
    local tw = tcache[key]
    if not tw then
        if tcount > 600 then
            for _, w in pairs(tcache) do pcall(function() w:free() end) end
            tcache, tcount = {}, 0
        end
        tw = ColorText:new{ text = text, face = Font:getFace(face or "cfont", K.fs(px)), bold = bold, fgcolor = color or BLACK }
        tcache[key] = tw
        tcount = tcount + 1
    end
    return tw
end
-- centred in box; color may be a colour object or true (= white)
function K.drawText(bb, text, px, x, y, w, h, color, bold, face)
    local tw = K.text(text, px, color, bold, face)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
    return s.w
end
-- left-aligned at (x, y top)
function K.drawTextL(bb, text, px, x, y, color, bold, face)
    local tw = K.text(text, px, color, bold, face)
    tw:paintTo(bb, x, y)
    return tw:getSize().w
end
function K.textWidth(text, px, bold) return K.text(text, px, nil, bold):getSize().w end
-- word-wrapped text in a box (left aligned); returns height used
function K.drawWrapped(bb, text, px, x, y, w, color, bold, line_gap)
    local words = {}
    for wd in tostring(text):gmatch("%S+") do words[#words + 1] = wd end
    local line, yy = "", y
    local lh = math.floor(px * (line_gap or 1.3))
    for i, wd in ipairs(words) do
        local try = line == "" and wd or (line .. " " .. wd)
        if K.textWidth(try, px, bold) > w and line ~= "" then
            K.drawTextL(bb, line, px, x, yy, color, bold)
            yy = yy + lh
            line = wd
        else
            line = try
        end
        if i == #words then K.drawTextL(bb, line, px, x, yy, color, bold); yy = yy + lh end
    end
    return yy - y
end

-- Empty-state card for a board with nothing in it yet: a big symbol in a pale disc, a bold title and a
-- centred, wrapped hint (e.g. which button to press). K.empty(bb, x, y, w, h, "☐", "No books out", "Tap ＋ Book…")
-- Draw it after an early "if #list == 0 then K.empty(...) return end". color tints the disc (default grey).
function K.empty(bb, x, y, w, h, symbol, title, hint, color)
    local cx = x + math.floor(w / 2)
    local top = y + math.max(20, math.floor(h * 0.18))
    local r = 90
    K.circle(bb, cx, top + r, r, color or K.GRAY_E)
    K.drawText(bb, symbol or "☐", 96, cx - r, top, 2 * r, 2 * r, (type(color) == "nil") and K.GRAY or K.WHITE, true)
    local ty = top + 2 * r + 30
    K.drawText(bb, title or "", 40, x + 20, ty, w - 40, 60, K.BLACK, true)
    ty = ty + 80
    if hint then
        local words, line, maxw = {}, "", w - 160
        for wd in tostring(hint):gmatch("%S+") do words[#words + 1] = wd end
        for i, wd in ipairs(words) do
            local try = line == "" and wd or (line .. " " .. wd)
            if K.textWidth(try, 30) > maxw and line ~= "" then
                K.drawText(bb, line, 30, x, ty, w, 44, K.DARK); ty = ty + 44; line = wd
            else line = try end
            if i == #words then K.drawText(bb, line, 30, x, ty, w, 44, K.DARK) end
        end
    end
end

-- ---------------------------------------------------------------- drawing
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    t = t or 3
    local half = math.floor(t / 2)
    for i = 0, n, math.max(1, math.floor(t / 2)) do
        fill(bb, math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color or BLACK)
    end
end
function K.box(bb, x, y, w, h, fillc, border, t)
    if fillc then fill(bb, x, y, w, h, fillc) end
    if type(border) ~= "boolean" then K.border(bb, x, y, w, h, t or 3, border or BLACK) end
end
function K.rbox(bb, x, y, w, h, fillc, border, t, r)
    r = r or math.floor(math.min(w, h) / 6)
    if fillc then K.rrect(bb, x, y, w, h, fillc, r) end
    if type(border) ~= "boolean" then K.border(bb, x, y, w, h, t or 3, border or BLACK, r) end
end
function K.disc(bb, cx, cy, r, fillc, border, t)
    K.circle(bb, cx, cy, r, border or BLACK)
    if fillc then K.circle(bb, cx, cy, r - (t or 3), fillc) end
end
function K.ring(bb, cx, cy, r, color, t) K.circle(bb, cx, cy, r, color or BLACK, t or 3) end
-- filled polygon by scanlines (pts = {x1,y1,x2,y2,...})
function K.poly(bb, pts, color)
    local miny, maxy = math.huge, -math.huge
    for i = 2, #pts, 2 do miny = math.min(miny, pts[i]); maxy = math.max(maxy, pts[i]) end
    local n = #pts / 2
    for y = math.floor(miny), math.ceil(maxy) do
        local xs = {}
        for i = 1, n do
            local j = i % n + 1
            local x1, y1, x2, y2 = pts[2 * i - 1], pts[2 * i], pts[2 * j - 1], pts[2 * j]
            if (y1 <= y and y2 > y) or (y2 <= y and y1 > y) then
                xs[#xs + 1] = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            end
        end
        table.sort(xs)
        for k = 1, #xs - 1, 2 do
            local a, b = math.floor(xs[k]), math.ceil(xs[k + 1])
            if b > a then fill(bb, a, y, b - a, 1, color) end
        end
    end
end
-- playing-card pip suits
K.SUITS = { "♠", "♥", "♦", "♣" }
function K.suitColor(s) return (s == 2 or s == 3) and K.C.red or BLACK end
function K.card(bb, x, y, w, h, rank, suit, faceup, sel)
    local RANKS = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    if not faceup then
        K.rbox(bb, x, y, w, h, K.C.blue, BLACK, 2, math.floor(w / 8))
        K.border(bb, x + 6, y + 6, w - 12, h - 12, 2, WHITE, math.floor(w / 10))
        return
    end
    K.rbox(bb, x, y, w, h, sel and K.C.lyellow or WHITE, sel and K.C.orange or BLACK, sel and 5 or 2, math.floor(w / 8))
    local col = K.suitColor(suit)
    local px = math.max(18, math.floor(w * 0.34))
    K.drawTextL(bb, RANKS[rank] .. K.SUITS[suit], px, x + 6, y + 4, col, true)
    if h > w * 1.1 then K.drawText(bb, K.SUITS[suit], math.floor(w * 0.6), x, y + math.floor(h * 0.3), w, math.floor(h * 0.6), col) end
end

-- ---------------------------------------------------------------- settings
function K.settings(app, file)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local dir = KT and KT.dataDir(app) or ("/tmp/kobotools-" .. app)
        if not KT then pcall(function() require("libs/libkoreader-lfs").mkdir(dir) end) end
        return require("luasettings"):open(dir .. "/" .. (file or "state.lua"))
    end)
    if ok then return res end
    logger.warn("ktkit settings:", res)
    -- in-memory fallback with the same API
    local t = {}
    return { readSetting = function(_, k, d) if t[k] == nil then return d end return t[k] end,
        saveSetting = function(_, k, v) t[k] = v end, flush = function() end, delSetting = function(_, k) t[k] = nil end }
end
function K.dataDir(app)
    local KT = package.loaded["kt_common"]
    if KT then return KT.dataDir(app) end
    local d = "/tmp/kobotools-" .. app
    pcall(function() require("libs/libkoreader-lfs").mkdir(d) end)
    return d
end

-- ---------------------------------------------------------------- widgets
-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold, on_pan)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    if on_pan then
        b.ges_events.PanBoard = { GestureRange:new{ ges = "pan", range = function() return b.dimen end } }
        b.ges_events.PanRelBoard = { GestureRange:new{ ges = "pan_release", range = function() return b.dimen end } }
        function b:onPanBoard(_, ges)
            on_pan(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y, false) return true
        end
        function b:onPanRelBoard(_, ges)
            on_pan(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y, true) return true
        end
    end
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local ok, err = pcall(paint, self, bb, x, y)
        if not ok then logger.err("ktkit paint:", err) end
    end
    local function safe(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then
            logger.err("ktkit tap:", err)
            UIManager:show(InfoMessage:new{ text = "Error: " .. tostring(err), timeout = 4 })
        end
    end
    function b:onTapBoard(_, ges)
        if on_tap then safe(on_tap, self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then safe(on_hold, self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y)
        elseif on_tap then safe(on_tap, self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

function K.status(w, h, px, color)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px or 36)), bold = true, max_width = w - 40, fgcolor = color or BLACK }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return { widget = cc, set = function(text) tw:setText(tostring(text)) end }
end

-- row of equally wide buttons. specs: { {text=, callback=, bg=colour, invert=bool}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local cb = sp.callback
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(8),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = sp.bg,
            callback = function()
                local ok, err = pcall(cb)
                if not ok then
                    logger.err("ktkit button:", err)
                    UIManager:show(InfoMessage:new{ text = "Error: " .. tostring(err), timeout = 4 })
                end
            end,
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

function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(110 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(108 * u)
    L.gap = math.floor(14 * u)
    L.side = math.floor(30 * u)
    L.bottom = math.floor(20 * u)
    L.avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, L.avail)
    L.bw = W - 2 * L.side -- full board width
    return L
end

-- coloured header band with title and an Exit ✕ box on the right
-- perceived brightness 0..255 of a colour (RGB32 or grey cdata)
function K.lum(c)
    local ok, v = pcall(function() return 0.3 * c.r + 0.59 * c.g + 0.11 * c.b end)
    if ok and v then return v end
    ok, v = pcall(function() return c.a end)
    return ok and tonumber(v) or 0
end
-- a pale version of a colour (for button and band tints): f = how far towards white
function K.lighten(c, f)
    f = f or 0.72
    local ok, v = pcall(function()
        return K.rgb(math.floor(c.r + (255 - c.r) * f), math.floor(c.g + (255 - c.g) * f), math.floor(c.b + (255 - c.b) * f))
    end)
    return ok and v or K.C.lblue
end
-- an app's own header colour also themes what it opens (menus' title bands, plain buttons): see kt_kit main.lua
function K.useAccent(color)
    if K.theme and type(color) ~= "nil" and type(color) ~= "boolean" then
        K.theme.accent = color
        K.theme.tint = K.lighten(color)
    end
end
function K.header(L, title, color, on_exit, extra)
    return K.board(L.W, L.header, function(_, bb, x, y)
        local bg = color or K.C.blue
        local light = K.lum(bg) > 175
        local fg = light and BLACK or WHITE
        local mark = light and BLACK or bg
        fill(bb, x, y, L.W, L.header, bg)
        K.drawText(bb, title, math.floor(56 * L.u), x + L.header, y, L.W - 2 * L.header, L.header, fg, true)
        local s = math.floor(L.header * 0.72)
        local bx, by = x + L.W - L.header + math.floor((L.header - s) / 2), y + math.floor((L.header - s) / 2)
        K.rrect(bb, bx, by, s, s, WHITE, math.floor(s / 5))
        K.drawText(bb, "✕", math.floor(52 * L.u), bx, by, s, s, mark, true)
        if extra then
            K.rrect(bb, x + math.floor((L.header - s) / 2), by, s, s, WHITE, math.floor(s / 5))
            K.drawText(bb, extra.text, math.floor(48 * L.u), x + math.floor((L.header - s) / 2), by, s, s, mark, true)
        end
    end, function(_, tx)
        if tx > L.W - L.header * 1.2 then on_exit()
        elseif extra and tx < L.header * 1.2 then extra.callback() end
    end)
end

-- Full-screen app root. o = { title, color, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction), left = {text=, callback=} }
function K.root(L, o)
    K.useAccent(o.color)
    local root
    local vg = VerticalGroup:new{ align = "center" }
    vg[#vg + 1] = K.header(L, o.title, o.color, function() root:exit() end, o.left)
    if o.status then vg[#vg + 1] = o.status.widget end
    if o.board then vg[#vg + 1] = o.board end
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows or {}) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    root = InputContainer:new{
        name = "kt_game", covers_fullscreen = true, kt_has_x = true, kt_header = L.header,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{ background = o.bg or WHITE, bordersize = 0, padding = 0, margin = 0, width = L.W, height = L.H, vg },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        if o.on_exit then pcall(o.on_exit) end
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = { KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } } }
        function root:onKTSwipe(_, ges)
            local ok, err = pcall(o.on_swipe, ges.direction)
            if not ok then logger.err("ktkit swipe:", err) end
            return true
        end
    end
    local count = 0
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then UIManager:setDirty(self, "full")
        else UIManager:setDirty(self, "ui") end
    end
    return root
end

-- One-call game frame.
-- o = { title, color, rows = { {spec,...}, ... } (button rows), paint(bb,x,y,w,h), tap(x,y), hold(x,y),
--       board_h (optional fixed board height), square (bool: square board), on_close, on_swipe, status_px }
-- returns G = { root, L, status, board, redraw(full), set(text), buttons[r][c] }
function K.game(o)
    K.useAccent(o.color) -- before the rows: their buttons take the tint
    local nrows = #(o.rows or {})
    local L = K.layout(nrows)
    local G = { L = L }
    local bh = o.board_h or (o.square and L.board or L.avail)
    local bw = o.square and L.board or L.bw
    G.bw, G.bh = bw, bh
    G.status = K.status(L.W, L.status, o.status_px or 36, o.status_color)
    G.set = G.status.set
    G.board = o.board_widget or K.board(bw, bh, function(_, bb, x, y) o.paint(bb, x, y, bw, bh) end,
        o.tap and function(_, x, y) o.tap(x, y) end,
        o.hold and function(_, x, y) o.hold(x, y) end,
        o.pan and function(_, x, y, rel) o.pan(x, y, rel) end)
    local rows = {}
    G.buttons = {}
    for i, specs in ipairs(o.rows or {}) do
        local r = K.row(specs, L.W - 2 * L.side, L.btn, L.gap, o.btn_px or 32)
        G.buttons[i] = r.buttons
        rows[i] = HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local boardw = CenterContainer:new{ dimen = Geom:new{ w = L.W, h = bh }, G.board }
    G.root = K.root(L, { title = o.title, color = o.color, status = G.status, board = boardw, rows = rows,
        on_close = o.on_close, on_swipe = o.on_swipe, left = o.left, on_exit = o.on_exit, bg = o.bg })
    -- o.keep = { app = name, get = fn -> table (nil = nothing to keep, e.g. solved; false = leave the last save alone),
    --           set = fn(t) -> false if unusable }
    -- keeps the game in progress in <app>/game.lua: saved at every redraw, restored here when the app opens.
    local persist
    if o.keep then
        local kst = K.settings(o.keep.app, "game.lua")
        persist = function()
            local ok, t = pcall(o.keep.get)
            if not ok then logger.warn("ktkit keep:", t) return end
            if t == false then return end -- e.g. the computer is thinking: keep the last save
            if type(t) == "table" then kst:saveSetting("game", K.plain(t)) else kst:delSetting("game") end
            pcall(kst.flush, kst)
        end
        local saved = kst:readSetting("game")
        if type(saved) == "table" then
            -- a restore that fails partway (a damaged save) must not leave half of it in the game. Note the
            -- game's state as set() can reach it (its upvalues, and those of the functions it calls, i.e. the
            -- app's locals) and the fresh game it holds now; on failure put both back.
            local set = o.keep.set
            local ups, seen = {}, {}
            local function collect(f, depth)
                if seen[f] or depth > 4 then return end
                seen[f] = true
                for i = 1, 255 do
                    local name, v = debug.getupvalue(f, i)
                    if not name then break end
                    ups[#ups + 1] = { f, i, v }
                    if type(v) == "function" then collect(v, depth + 1) end
                end
            end
            local okf, fresh = pcall(o.keep.get)
            fresh = okf and type(fresh) == "table" and K.plain(fresh) or nil
            pcall(collect, set, 1)
            local ok, good = pcall(set, saved)
            if not ok then logger.warn("ktkit keep restore:", good) end
            if not ok or good == false then
                -- tables the failed restore changed in place: write the fresh game back through set() ...
                if fresh then pcall(set, fresh) end
                -- ... then every local back to what it held (messages and counters too)
                for _, u in ipairs(ups) do pcall(debug.setupvalue, u[1], u[2], u[3]) end
                kst:delSetting("game"); pcall(kst.flush, kst)
            else G.resumed = true end
        end
        G.persist = persist
    end
    function G.redraw(full) if persist then persist() end G.root:refresh(full) end
    if o.board_widget then o.board_widget.root = G.root end
    function G.show()
        UIManager:show(G.root); G.root:refresh(true)
        if G.resumed and not G.resumed_told then
            -- a toast: gone at the first tap, which still reaches the game
            G.resumed_told = true
            pcall(function()
                local Notification = require("ui/widget/notification")
                UIManager:show(Notification:new{ text = "↺  Resumed where you left off", timeout = 2.5 })
            end)
        end
    end
    function G.exit() G.root:exit() end
    return G
end

-- Deep copy keeping only what LuaSettings can write back (numbers, strings, booleans, tables):
-- a colour (cdata) or function in a saved table would otherwise leave an unreadable file.
function K.plain(t, seen)
    seen = seen or {}
    if seen[t] then return nil end
    seen[t] = true
    local o = {}
    for k, v in pairs(t) do
        local tk, tv = type(k), type(v)
        if (tk == "number" or tk == "string") then
            if tv == "table" then o[k] = K.plain(v, seen)
            elseif tv == "number" or tv == "string" or tv == "boolean" then o[k] = v end
        end
    end
    seen[t] = nil
    return o
end

-- cell geometry helper for an R x C grid inside w x h, square cells, centred.
function K.grid(w, h, R, C)
    local cell = math.floor(math.min(w / C, h / R))
    local ox, oy = math.floor((w - cell * C) / 2), math.floor((h - cell * R) / 2)
    return {
        cell = cell, ox = ox, oy = oy, R = R, C = C,
        xy = function(r, c) return ox + (c - 1) * cell, oy + (r - 1) * cell end, -- 1-based
        hit = function(x, y)
            local c, r = math.floor((x - ox) / cell) + 1, math.floor((y - oy) / cell) + 1
            if x < ox or y < oy or c < 1 or c > C or r < 1 or r > R then return nil end
            return r, c
        end,
    }
end

-- ---------------------------------------------------------------- dialogs & lists
function K.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = tostring(text), timeout = timeout or 4 })
end
function K.confirm(text, ok_cb, ok_text, cancel_cb, cancel_text)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text or "OK", ok_callback = ok_cb, cancel_callback = cancel_cb,
        cancel_text = cancel_text })
end
function K.input(title, hint, cb, initial, numeric, multiline)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title, input = initial or "", input_hint = hint,
        input_type = numeric and "number" or nil,
        allow_newline = multiline or nil, fullscreen = multiline or nil,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "OK", is_enter_default = not multiline, callback = function()
                local t = dlg:getInputText()
                UIManager:close(dlg)
                local ok, err = pcall(cb, t)
                if not ok then logger.err("ktkit input:", err); K.info("Error: " .. tostring(err)) end
            end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
    return dlg
end
-- pick one of options (list of strings) -> cb(index, text)
function K.choose(title, options, cb)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dlg
    local buttons = {}
    for i, t in ipairs(options) do
        buttons[#buttons + 1] = {{ text = t, callback = function()
            UIManager:close(dlg)
            local ok, err = pcall(cb, i, t)
            if not ok then logger.err("ktkit choose:", err); K.info("Error: " .. tostring(err)) end
        end }}
    end
    buttons[#buttons + 1] = {{ text = "Cancel", callback = function() UIManager:close(dlg) end }}
    dlg = ButtonDialog:new{ title = title, buttons = buttons }
    UIManager:show(dlg)
end

-- Full-screen list. o = { title, items, on_close, per_page, font_size, multiline }
-- Items: { text=, mandatory=, callback=, hold_callback= }
-- A Menu whose multi-line rows are never shorter than a normal row: KOReader sizes each row of a
-- multi-line menu to its text, so a one-line item became a thin strip, too small to tap.
local KMenu
local function kmenuClass()
    if KMenu then return KMenu end
    local Menu = require("ui/widget/menu")
    KMenu = Menu:extend{}
    function KMenu:setupItemHeights()
        Menu.setupItemHeights(self)
        if #self.item_table == 0 then return end
        local minh = math.floor(self.available_height / math.max(1, self.perpage or 10))
        local pages, items, h = {}, {}, 0
        for i, item in ipairs(self.item_table) do
            item.height = math.max(item.height or 0, minh)
            if #items > 0 and h + item.height > self.available_height then
                pages[#pages + 1] = items
                items, h = {}, 0
            end
            items[#items + 1] = i
            h = h + item.height
        end
        pages[#pages + 1] = items
        self.page_items = pages
    end
    return KMenu
end

K.tallMenu = kmenuClass

function K.menu(o)
    local Menu = (o.multiline or o.max_lines) and kmenuClass() or require("ui/widget/menu")
    local m = Menu:new{
        title = o.title, item_table = o.items or {},
        width = Screen:getWidth(), height = Screen:getHeight(),
        is_borderless = true, is_popout = false, is_enable_shortcut = false,
        items_per_page = o.per_page or 10, items_font_size = o.font_size,
        title_bar_left_icon = o.left_icon, close_callback = o.on_close,
        multilines_show_more_text = o.multiline, items_max_lines = o.max_lines,
        single_line = o.single_line,
    }
    m.onMenuSelect = function(_, item)
        if item.callback then
            local ok, err = pcall(item.callback)
            if not ok then logger.err("ktkit menu:", err); K.info("Error: " .. tostring(err)) end
        end
        return true
    end
    m.onMenuHold = function(_, item)
        if item.hold_callback then pcall(item.hold_callback) end
        return true
    end
    if o.on_left then m.onLeftButtonTap = o.on_left end
    UIManager:show(m)
    return m
end
function K.refill(m, title, items) m:switchItemTable(title, items) end
function K.close(w) if w then UIManager:close(w) end end

function K.viewer(title, text, opts)
    opts = opts or {}
    local TextViewer = require("ui/widget/textviewer")
    local v = TextViewer:new{
        title = title, text = text, width = Screen:getWidth(), height = Screen:getHeight(),
        text_type = "general",
        text_types = { general = { monospace_font = opts.mono or false, font_size = opts.font_size or 24, justified = false } },
        buttons_table = opts.buttons, add_default_buttons = opts.buttons and true or nil,
        auto_para_direction = true,
    }
    UIManager:show(v)
    return v
end

-- Reference app: sections = { {name, items = { {title, body}, ... } }, ... }  (single section -> flat)
function K.reference(title, sections, on_close, opts)
    opts = opts or {}
    local function itemsFor(sec)
        local items = {}
        for _, it in ipairs(sec.items) do
            items[#items + 1] = { text = it[1], mandatory = opts.mandatory and it[3] or nil, callback = function()
                K.viewer(it[1], it[2], { font_size = opts.font_size or 26, mono = opts.mono })
            end }
        end
        return items
    end
    if #sections == 1 then
        return K.menu{ title = title, items = itemsFor(sections[1]), on_close = on_close, per_page = opts.per_page }
    end
    local top = {}
    for _, sec in ipairs(sections) do
        top[#top + 1] = { text = sec.name, mandatory = tostring(#sec.items), callback = function()
            K.menu{ title = sec.name, items = itemsFor(sec), per_page = opts.per_page }
        end }
    end
    return K.menu{ title = title, items = top, on_close = on_close, per_page = opts.per_page }
end

-- ---------------------------------------------------------------- network
function K.urlencode(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end
-- Blocking HTTP GET (follows redirects). Returns body, final_url, headers or nil, errmsg. Never throws.
function K.fetch(url, headers, max_bytes)
    local ok, body, final, rh = pcall(function()
        local socketutil = require("socketutil")
        local hdrs = headers or {}
        hdrs["User-Agent"] = hdrs["User-Agent"] or "Mozilla/5.0 (Linux; Kobo) kobotools/2.0"
        hdrs["Accept-Encoding"] = "identity"
        for _hop = 1, 7 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(12, 45)
            local r, code, rh = http.request{ url = url, method = "GET", headers = hdrs, sink = socketutil.table_sink(sink) }
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(code) end
            if type(code) == "number" and code >= 300 and code < 400 and rh and rh.location then
                local loc = rh.location
                if loc:find("^//") then loc = url:match("^(https?:)") .. loc
                elseif loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc
                elseif not loc:find("^%a+://") then loc = url:gsub("[^/]*$", "") .. loc end
                url = loc
            else
                if code ~= 200 then return nil, "HTTP " .. tostring(code) end
                local b = table.concat(sink)
                if max_bytes and #b > max_bytes then b = b:sub(1, max_bytes) end
                return b, url, rh
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(body)
    end
    return body, final, rh
end
function K.getJSON(url, headers)
    local body, err = K.fetch(url, headers)
    if not body then return nil, err end
    local json = require("json")
    local ok, data = pcall(function() return json.decode(body) end)
    if not ok or type(data) ~= "table" then return nil, "bad response" end
    -- JSON null decodes to a sentinel; turn it into nil so `x or default` works
    local null = json.null
    local function clean(t, depth)
        if depth > 12 then return end
        for k, v in pairs(t) do
            if v == null or type(v) == "function" or type(v) == "userdata" then t[k] = nil
            elseif type(v) == "table" then clean(v, depth + 1) end
        end
    end
    clean(data, 0)
    return data
end
-- K.work(text, fn, done): run fn() when online (KOReader may ask to turn Wi-Fi on first), with a busy
-- message; done(a, b, ...) gets fn's results. Errors -> InfoMessage, never a crash.
-- K.busy(text, fn, done) (= K.work(text, fn, done, { offline = true })): the same busy message and error
-- handling for slow work that needs no network (making a puzzle, a big search); it never touches Wi-Fi.
function K.work(text, fn, done, opts)
    local function go()
        local msg = InfoMessage:new{ text = text or "Loading…" }
        UIManager:show(msg)
        UIManager:forceRePaint()
        local res = (function(...) return { n = select("#", ...), ... } end)(pcall(fn))
        local ok, a = res[1], res[2]
        UIManager:close(msg)
        UIManager:forceRePaint()
        if not ok then
            logger.err("ktkit work:", a)
            -- the log keeps "file.lua:12:"; the person only needs the message
            K.info("Error: " .. (tostring(a):gsub("^[^\n]-%.lua:%d+: ", "")), 5)
            return
        end
        if done then
            local ok2, err = pcall(done, unpack(res, 2, math.max(2, res.n)))
            if not ok2 then logger.err("ktkit done:", err); K.info("Error: " .. (tostring(err):gsub("^[^\n]-%.lua:%d+: ", "")), 5) end
        end
    end
    if type(opts) == "table" and opts.offline then return go() end
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.runWhenOnline then NetworkMgr:runWhenOnline(go) else go() end
end
function K.busy(text, fn, done) return K.work(text, fn, done, { offline = true }) end
-- html entities / tags -> plain text
function K.unescape(s)
    if not s then return "" end
    local ents = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", mdash = "—", ndash = "–",
        hellip = "…", rsquo = "’", lsquo = "‘", rdquo = "”", ldquo = "“", copy = "©", deg = "°", eacute = "é" }
    s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and require("util").unicodeCodepointToUtf8(n) or "" end)
    s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and require("util").unicodeCodepointToUtf8(n) or "" end)
    s = s:gsub("&(%a+);", function(e) return ents[e] or ("&" .. e .. ";") end)
    return s
end
function K.strip(html)
    if not html then return "" end
    html = html:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    html = html:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
    html = html:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
    html = html:gsub("<[bB][rR]%s*/?>", "\n"):gsub("</[pP]>", "\n\n"):gsub("<[lL][iI][^>]*>", "\n• ")
    html = html:gsub("<[^>]+>", "")
    html = K.unescape(html)
    html = html:gsub("[ \t]+", " "):gsub("\n%s*\n%s*\n+", "\n\n")
    return (html:gsub("^%s+", ""):gsub("%s+$", ""))
end
-- minimal RSS/Atom parser -> { {title, link, desc, date}, ... }
function K.parseFeed(xml)
    local items = {}
    for block in xml:gmatch("<item[%s>].-</item>") do
        items[#items + 1] = {
            title = K.strip(block:match("<title[^>]*>(.-)</title>") or ""),
            link = K.strip(block:match("<link[^>]*>(.-)</link>") or ""),
            desc = K.strip(block:match("<description[^>]*>(.-)</description>") or block:match("<content:encoded>(.-)</content:encoded>") or ""),
            date = K.strip(block:match("<pubDate>(.-)</pubDate>") or block:match("<dc:date>(.-)</dc:date>") or ""),
        }
    end
    if #items == 0 then
        for block in xml:gmatch("<entry[%s>].-</entry>") do
            items[#items + 1] = {
                title = K.strip(block:match("<title[^>]*>(.-)</title>") or ""),
                link = block:match("<link[^>]-rel=\"alternate\"[^>]-href=\"([^\"]+)\"") or block:match("<link[^>]-href=\"([^\"]+)\"") or "",
                desc = K.strip(block:match("<summary[^>]*>(.-)</summary>") or block:match("<content[^>]*>(.-)</content>") or ""),
                date = K.strip(block:match("<updated>(.-)</updated>") or block:match("<published>(.-)</published>") or ""),
            }
        end
    end
    return items
end
-- open a URL in the Lite Web browser on top of the current app (if installed)
function K.web(url)
    local fn = rawget(_G, "KT_APPS") and _G.KT_APPS.liteweb
    if fn then fn(function() end, url) else K.info("Lite Web is not installed.\n" .. tostring(url)) end
end
-- Feed reader: feeds = { {name, url}, ... }. Tap an item: summary viewer with "Open page" button.
function K.feedApp(title, feeds, on_close)
    local function showItems(name, items)
        local list = {}
        for _, it in ipairs(items) do
            list[#list + 1] = { text = it.title ~= "" and it.title or "(untitled)", callback = function()
                local v
                v = K.viewer(it.title, (it.date ~= "" and (it.date .. "\n\n") or "") .. (it.desc ~= "" and it.desc or "(no summary)") .. "\n\n" .. it.link, {
                    buttons = {{ { text = "Open page", callback = function() K.web(it.link) end } }} })
            end }
        end
        if #list == 0 then list[1] = { text = "(no items)" } end
        K.menu{ title = name, items = list, multiline = true, max_lines = 3 }
    end
    local function load(f)
        K.work("Loading " .. f[1] .. "…", function()
            local body, err = K.fetch(f[2])
            if not body then return nil, err end
            return K.parseFeed(body)
        end, function(items, err)
            if not items then K.info("Could not load: " .. tostring(err)) return end
            showItems(f[1], items)
        end)
    end
    if #feeds == 1 then
        local m = K.menu{ title = title, items = {{ text = "Open " .. feeds[1][1], callback = function() load(feeds[1]) end }}, on_close = on_close }
        load(feeds[1])
        return m
    end
    local top = {}
    for _, f in ipairs(feeds) do top[#top + 1] = { text = f[1], callback = function() load(f) end } end
    return K.menu{ title = title, items = top, on_close = on_close }
end

-- ---------------------------------------------------------------- misc
function K.shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end
function K.copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = K.copy(v) end
    return c
end
-- deep equality of plain Lua values (tables compared by contents)
function K.same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if not K.same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- ---------------------------------------------------------------- undo for puzzles
-- local U = K.undo(function() return { grid, marks } end)   -- the game's state tables (current ones)
-- tap = U.wrap(tap); Clear = U.wrap(clear)   -- records the state before fn if fn changed it
-- U.pop() -> true after restoring the previous state in place (same tables, so the game's closures see it)
-- A new level that builds new tables makes the old history stale: pop() then drops it and returns false.
-- With set: live() may return any values (named keys, scalars too) and pop() calls set(copy of the
-- snapshot) to assign them back; call U.reset() on a new deal then.
function K.undo(live, max, set)
    local U, stack = {}, {}
    local function ids() local t = live(); local out = {} for i, v in ipairs(t) do out[i] = v end return out end
    function U.wrap(fn)
        return function(...)
            local before, who = K.copy(live()), ids()
            local r = { fn(...) }
            if not K.same(before, live()) then
                stack[#stack + 1] = { snap = before, ids = who }
                if #stack > (max or 300) then table.remove(stack, 1) end
            end
            return unpack(r)
        end
    end
    function U.pop()
        local e = table.remove(stack)
        if not e then return false end
        if set then set(K.copy(e.snap)); return true end
        local cur = live()
        for i, t in ipairs(cur) do if e.ids[i] ~= t then stack = {} return false end end
        for i, t in ipairs(cur) do
            for k in pairs(t) do t[k] = nil end
            for k, v in pairs(e.snap[i]) do t[k] = K.copy(v) end
        end
        return true
    end
    function U.reset() stack = {} end
    function U.count() return #stack end
    return U
end

-- seed the RNG; returns the seed. K.seed(s) re-seeds with s, so a "Restart" can deal the same board again.
function K.seed(s)
    s = s or (os.time() + math.floor(os.clock() * 1000))
    math.randomseed(s)
    return s
end
-- English word list (SCOWL, see WORDS_LICENSE.txt): lowercase a-z, 3-8 letters.
-- K.words() -> { set = {word=true}, list = {...}, byLen = {[n] = {...}} }, loaded once.
local KIT_DIR = (debug.getinfo(1, "S").source or ""):match("^@(.*/)") or "./"
local BLOCK = { fuck = 1, shit = 1, cunt = 1, piss = 1, cock = 1, dick = 1, twat = 1, wank = 1, slut = 1, whore = 1, bitch = 1, bastard = 1, nigger = 1, nigga = 1, fag = 1, faggot = 1, dyke = 1, kike = 1, spic = 1, chink = 1, gook = 1, retard = 1, rape = 1, raped = 1, rapist = 1, tits = 1, titty = 1, porn = 1, anal = 1, anus = 1, penis = 1, vagina = 1, crap = 1, damn = 1, homo = 1, coon = 1, wop = 1, jap = 1, nazi = 1, nazis = 1, shitty = 1, fucker = 1, fucked = 1, fucks = 1, pussy = 1, boob = 1, boobs = 1, horny = 1, sexy = 1, semen = 1, sperm = 1, orgasm = 1, dildo = 1, bong = 1 }
function K.words()
    if K._words then return K._words end
    local set, list, byLen = {}, {}, {}
    local f = io.open(KIT_DIR .. "words_en.txt", "r")
    if f then
        for w in f:lines() do
            set[w] = true
            list[#list + 1] = w
            local n = #w
            byLen[n] = byLen[n] or {}
            byLen[n][#byLen[n] + 1] = w
        end
        f:close()
    end
    K._words = { set = set, list = list, byLen = byLen }
    return K._words
end
-- true if a word is fine to use as a puzzle answer (not offensive)
function K.niceWord(w)
    if BLOCK[w] then return false end
    for b in pairs(BLOCK) do if #b >= 4 and w:find(b, 1, true) then return false end end
    return true
end
function K.clamp(v, a, b) return math.max(a, math.min(b, v)) end
-- schedule repeating fn every secs while alive() is true
function K.every(secs, fn, alive)
    local function tick()
        if alive and not alive() then return end
        local ok, err = pcall(fn)
        if not ok then logger.err("ktkit every:", err) return end
        UIManager:scheduleIn(secs, tick)
    end
    UIManager:scheduleIn(secs, tick)
end

-- ---------------------------------------------------------------- dates
-- Day numbers count calendar days (1970-01-01 = 0) by plain arithmetic on the date, so they are the
-- same in every time zone and across daylight-saving changes; K.today() is the local date.
--   K.dayNum("2026-03-01") -> 20513 (nil if not a date; "2026-02-30" counts on to 2026-03-02)
--   K.ymd(20513) -> "2026-03-01";  K.dayNum(K.today()) is today's number; n + 1 is the next day.
--   K.dayDate("%a %d %b", n) -> "Sun 01 Mar": an os.date format for day n, right in every time zone.
--   K.dayTime(n) -> os.time() of local noon on day n (for code that needs a timestamp).
-- Draw a day with K.dayDate, not os.date(fmt, n * 86400 + 43200), which shows the next day at UTC+12 and east.
function K.today() return os.date("%Y-%m-%d") end
local function daysFromCivil(y, m, d) -- proleptic Gregorian; month and day may run over (13, 0, 31 Feb...)
    y = y + math.floor((m - 1) / 12); m = (m - 1) % 12 + 1
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
local function civilFromDays(z)
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    return yoe + era * 400 + (m <= 2 and 1 or 0), m, d
end
function K.dayNum(ymd)
    local y, m, d = tostring(ymd):match("^(%d+)-(%d+)-(%d+)")
    if not y then return nil end
    return daysFromCivil(tonumber(y), tonumber(m), tonumber(d))
end
function K.ymd(daynum)
    local y, m, d = civilFromDays(math.floor(daynum))
    return string.format("%04d-%02d-%02d", y, m, d)
end
function K.dayDate(fmt, daynum) return os.date("!" .. (fmt or "%Y-%m-%d"), math.floor(daynum) * 86400 + 43200) end
function K.dayTime(daynum)
    local y, m, d = civilFromDays(math.floor(daynum))
    return os.time{ year = y, month = m, day = d, hour = 12 }
end

-- Read a number a person typed. Takes a decimal point or a decimal comma ("12.50", "12,50"), digit
-- groups of three split by spaces, apostrophes or the other mark ("1 234,50", "1,234.50", "1.234,50",
-- "1,234,567"), a sign (also "−"), an exponent ("1e3") and a currency sign at either end ("$12", "12,50 $").
-- One comma or one point alone is the decimal mark ("1,234" -> 1.234). Returns nil for "", text that isn't
-- a number ("abc", "1,2,3", "12.5.6", "0x10") and infinities; a number passed in comes back as it is.
local CURRENCY = { "$", "€", "£", "¥", "¢", "₹", "CHF", "CAD", "USD", "EUR" }
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function groups(int, seps) -- "1 234" / "1,234,567" -> digits, or nil when the groups aren't 1-3 then 3s
    local g = int:gsub("[" .. seps .. "]", "_")
    if not g:find("_", 1, true) then return g:match("^%d*$") end
    local first, rest = g:match("^(%d%d?%d?)(_.*)$")
    if not first or rest:gsub("_%d%d%d", "") ~= "" then return nil end
    return (g:gsub("_", ""))
end
function K.num(s)
    if type(s) == "number" then
        if s ~= s or s == math.huge or s == -math.huge then return nil end
        return s
    end
    if type(s) ~= "string" then return nil end
    s = s:gsub("\194\160", " "):gsub("\226\128\175", " "):gsub("\226\128\137", " ") -- no-break and thin spaces
    s = trim(s:gsub("\226\136\146", "-"):gsub("\226\128\153", "'")) -- minus sign, ’
    local neg = false
    local function sign() local c = s:sub(1, 1) if c == "-" or c == "+" then neg = neg or c == "-"; s = trim(s:sub(2)) return true end end
    sign()
    for _, cur in ipairs(CURRENCY) do
        if s:sub(1, #cur) == cur then s = trim(s:sub(#cur + 1)) end
        if #s > #cur and s:sub(-#cur) == cur then s = trim(s:sub(1, -#cur - 1)) end
    end
    if not neg then sign() end
    local mant, exp = s:match("^([%d%.,' ]+)([eE][+-]?%d+)$")
    if not mant then mant, exp = s:match("^([%d%.,' ]+)$"), "" end
    if not mant or not mant:find("%d") or mant:find("^[ ']") or mant:find("[ ']$") then return nil end
    local _, nd = mant:gsub("%.", "")
    local _, nc = mant:gsub(",", "")
    local dec -- the decimal mark, if any: the later of "." and ",", or the one that appears once
    if nd > 0 and nc > 0 then dec = (mant:find("%.[^%.]*$") > mant:find(",[^,]*$")) and "." or ","
    elseif nd == 1 then dec = "."
    elseif nc == 1 then dec = "," end
    local int, frac = mant, ""
    if dec then
        local at = mant:find(dec == "." and "%.[^%.]*$" or ",[^,]*$")
        int, frac = mant:sub(1, at - 1), mant:sub(at + 1)
        if not frac:find("^%d*$") then return nil end
    end
    int = groups(int, " '" .. (dec == "." and "," or dec == "," and "%." or ",%."))
    if not int or (int == "" and frac == "") then return nil end
    local n = tonumber((int == "" and "0" or int) .. (frac ~= "" and ("." .. frac) or "") .. exp)
    if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
    return neg and -n or n
end

-- multi-field form. fields = { {label, value, num=bool, hint=}, ... } -> cb({values}); ok_text = button (default "Save")
function K.form(title, fields, cb, ok_text)
    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local dlg
    local f = {}
    for i, fd in ipairs(fields) do
        f[i] = { description = fd[1], text = fd[2] ~= nil and tostring(fd[2]) or "", hint = fd.hint or fd[1], input_type = fd.num and "number" or nil }
    end
    dlg = MultiInputDialog:new{
        title = title, fields = f,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = ok_text or "Save", is_enter_default = true, callback = function()
                local vals = dlg:getFields()
                UIManager:close(dlg)
                local ok, err = pcall(cb, vals)
                if not ok then logger.err("ktkit form:", err); K.info("Error: " .. tostring(err)) end
            end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

-- Generic record list app.
-- o = { app, title, fields = { {key=, label=, num=bool, default=function()|value, hint=} },
--       text(rec) -> string, mandatory(rec) -> string|nil, sort(a,b), summary(recs) -> string|nil,
--       actions = { {text=, fn=function(rec, recs, save)} }, on_close, key = "records", per_page,
--       valid(rec) -> bool (optional: is a saved entry usable?) }
-- A damaged file never stops the list opening: entries that aren't records are dropped, a value of the
-- wrong type in a number field is read as a number (else 0), and an entry the app can't show
-- (text/mandatory fail, o.valid(rec) -> false, or o.sort can't compare it) gets its missing fields'
-- defaults, or is dropped when a field with no default is missing. A summary that fails is left out.
local function list1(t) local c = {} for i = 1, #t do c[i] = t[i] end return c end
local function cleanRecords(o, list)
    if type(list) ~= "table" then return {}, list ~= nil end
    local keys, out, changed = {}, {}, false
    for k, v in pairs(list) do
        if type(k) == "number" and type(v) == "table" then keys[#keys + 1] = k else changed = true end
    end
    table.sort(keys)
    local function default(fd)
        local okd, v = pcall(function() if type(fd.default) == "function" then return fd.default() end return fd.default end)
        if not okd then v = nil end
        if fd.num then return K.num(v) or 0 end
        if v == nil then return "" end
        return v
    end
    local function shows(r)
        return pcall(function()
            local t = o.text(r)
            if type(t) ~= "string" and type(t) ~= "number" then error("no text") end
            if o.mandatory then o.mandatory(r) end
            if o.valid and not o.valid(r) then error("rejected") end
        end)
    end
    for _, k in ipairs(keys) do
        local r = list[k]
        for _, fd in ipairs(o.fields or {}) do
            local v = r[fd.key]
            if v ~= nil and fd.num and type(v) ~= "number" then r[fd.key] = K.num(v) or 0; changed = true
            elseif v ~= nil and not fd.num and type(v) ~= "string" then
                r[fd.key] = type(v) == "number" and tostring(v) or default(fd); changed = true
            end
        end
        if r.created ~= nil and type(r.created) ~= "number" then r.created = tonumber(r.created); changed = true end
        local ok = shows(r)
        if not ok then
            -- fill in missing fields that have a default; one with none (e.g. a name) can't be guessed
            changed = true
            local has, guess = false, true
            for _, fd in ipairs(o.fields or {}) do
                if r[fd.key] ~= nil then has = true elseif fd.default == nil then guess = false end
            end
            if has and guess then
                for _, fd in ipairs(o.fields or {}) do if r[fd.key] == nil then r[fd.key] = default(fd) end end
                ok = shows(r)
            end
        end
        if ok then out[#out + 1] = r end
    end
    if o.sort and #out > 1 and not pcall(table.sort, list1(out), o.sort) then
        -- entries the order can't compare: drop the worst one until the rest sort
        changed = true
        repeat
            local worst, wn = nil, 0
            for i, r in ipairs(out) do
                local n = 0
                for j, x in ipairs(out) do
                    if i ~= j and not (pcall(o.sort, r, x) and pcall(o.sort, x, r)) then n = n + 1 end
                end
                if n > wn then worst, wn = i, n end
            end
            if not worst then break end
            table.remove(out, worst)
        until pcall(table.sort, list1(out), o.sort)
    end
    return out, changed
end
K._cleanRecords = cleanRecords -- for tests

function K.records(o)
    local st = K.settings(o.app)
    local key = o.key or "records"
    local recs, fixed = cleanRecords(o, st:readSetting(key))
    if fixed then logger.warn("ktkit records: repaired a damaged " .. key .. " list") end
    local m
    local function save() st:saveSetting(key, recs); st:flush() end
    local build
    local function edit(rec, typed)
        local fields = {}
        for i, fd in ipairs(o.fields) do
            local v = rec and rec[fd.key]
            if v == nil then v = type(fd.default) == "function" and fd.default() or fd.default end
            if typed then v = typed[i] end
            fields[i] = { fd.label, v, num = fd.num, hint = fd.hint }
        end
        K.form(rec and "Edit" or ("New " .. (o.noun or "entry")), fields, function(vals)
            -- number fields: a blank one is 0; one that can't be read as a number is refused (the form
            -- comes back with what was typed) rather than saved as 0
            local nums = {}
            for i, fd in ipairs(o.fields) do
                if fd.num then
                    local t = vals[i] == nil and "" or trim(tostring(vals[i]))
                    nums[i] = t == "" and 0 or K.num(t)
                    if nums[i] == nil then
                        edit(rec, vals)
                        K.info("“" .. tostring(fd.label) .. "” must be a number, like 12.50 or 12,50 (not “" .. t .. "”).", 6)
                        return
                    end
                end
            end
            local r = rec or {}
            for i, fd in ipairs(o.fields) do
                local v = vals[i]
                if fd.num then v = nums[i] end
                r[fd.key] = v
            end
            if not rec then r.created = os.time(); recs[#recs + 1] = r end
            if o.on_save then o.on_save(r, recs) end
            save(); build()
        end)
    end
    build = function()
        if o.sort then -- sorted on a copy: a comparator that chokes on an entry leaves the list as it was
            local c = list1(recs)
            if pcall(table.sort, c, o.sort) then for i = 1, #c do recs[i] = c[i] end end
        end
        local items = {{ text = "＋ Add " .. (o.noun or "entry"), bold = true, callback = function() edit(nil) end }}
        local oks, sum = true, nil
        if o.summary then oks, sum = pcall(o.summary, recs) end
        if not oks then logger.warn("ktkit records summary:", sum); sum = nil end
        if sum then items[#items + 1] = { text = sum, dim = false, callback = function()
            if o.on_summary then o.on_summary(recs) else K.viewer(o.title, sum) end
        end } end
        for _, extra in ipairs(o.top or {}) do
            items[#items + 1] = { text = extra.text, callback = function() extra.fn(recs, save, build) end }
        end
        for i, r in ipairs(recs) do
            items[#items + 1] = { text = o.text(r), mandatory = o.mandatory and o.mandatory(r) or nil, callback = function()
                local acts = { "Edit", "Delete" }
                for _, a in ipairs(o.actions or {}) do acts[#acts + 1] = a.text end
                K.choose(o.text(r), acts, function(j)
                    if j == 1 then edit(r)
                    elseif j == 2 then K.confirm("Delete this " .. (o.noun or "entry") .. "?", function() table.remove(recs, i); save(); build() end, "Delete")
                    else o.actions[j - 2].fn(r, recs, save); save(); build() end
                end)
            end }
        end
        if m then K.refill(m, o.title, items)
        else m = K.menu{ title = o.title, items = items, on_close = o.on_close, per_page = o.per_page or 10 } end
    end
    build()
    return m
end

-- Calculator-style app: inputs listed at the top (tap to edit), results below.
-- o = { app, title, inputs = { {key=, label=, default=, num=bool, multiline=bool, choices={...}} },
--       compute(v) -> { {label, value}, ... } or string, on_close, mono }
-- A number input takes "12.50" or "12,50" (see K.num); a saved value that isn't usable goes back to its default.
function K.calcApp(o)
    local st = K.settings(o.app)
    local v = st:readSetting("inputs")
    if type(v) ~= "table" then v = {} end -- a damaged file: start from the defaults
    for _, inp in ipairs(o.inputs) do
        local x = v[inp.key]
        if inp.num and x ~= nil then x = K.num(x) -- saved as text by another version, or junk
        elseif type(x) ~= "string" and type(x) ~= "number" then x = nil end
        if x == nil then x = inp.default end
        v[inp.key] = x
    end
    local m
    local build
    local function show(val) val = tostring(val == nil and "" or val); val = val:gsub("\n", " ⏎ "); return #val > 40 and (val:sub(1, 38) .. "…") or val end
    build = function()
        local items = {}
        for _, inp in ipairs(o.inputs) do
            items[#items + 1] = { text = "✎ " .. inp.label, mandatory = show(v[inp.key]), callback = function()
                local function set(t)
                    if inp.num then
                        local n = K.num(t)
                        if n == nil then -- a blank keeps the old value; anything else unreadable says so
                            if trim(tostring(t or "")) ~= "" then K.info("“" .. tostring(inp.label) .. "” must be a number, like 12.50 or 12,50.", 6) end
                            return
                        end
                        t = n
                    end
                    v[inp.key] = t
                    st:saveSetting("inputs", v); st:flush()
                    build()
                end
                if inp.choices then K.choose(inp.label, inp.choices, function(_, t) set(t) end)
                else K.input(inp.label, inp.hint or "", set, v[inp.key] ~= nil and tostring(v[inp.key]) or "", inp.num, inp.multiline) end
            end }
        end
        local ok, res = pcall(o.compute, v)
        if not ok then res = { { "Error", tostring(res):gsub("^.-:%d+: ", "") } } end
        if type(res) == "string" then res = { { res, "" } } end
        items[#items + 1] = { text = "──────── results ────────", callback = function() end }
        local all = {}
        for _, r in ipairs(res or {}) do
            all[#all + 1] = r[1] .. (r[2] ~= "" and (": " .. tostring(r[2])) or "")
            items[#items + 1] = { text = "▸ " .. r[1], mandatory = show(r[2]), callback = function()
                K.viewer(r[1], tostring(r[2]), { mono = o.mono, font_size = 28 })
            end }
        end
        items[#items + 1] = { text = "Show all results", callback = function() K.viewer(o.title, table.concat(all, "\n\n"), { mono = o.mono }) end }
        if m then K.refill(m, o.title, items)
        else m = K.menu{ title = o.title, items = items, on_close = o.on_close, per_page = o.per_page or 11 } end
    end
    build()
    return m
end
function K.fmt(n, d)
    if type(n) ~= "number" then return tostring(n) end
    if n ~= n then return "—" end
    if math.abs(n) >= 1e15 or (math.abs(n) < 1e-6 and n ~= 0) then return string.format("%.6g", n) end
    local s = string.format("%." .. (d or 4) .. "f", n)
    if s:find("%.") then s = s:gsub("0+$", ""):gsub("%.$", "") end
    if s == "-0" then s = "0" end
    return s
end

-- ---------------------------------------------------------------- charts
-- bar chart: vals = { {label, value}, ... }
function K.bars(bb, x, y, w, h, vals, colors, fmt)
    local mx = 0
    for _, v in ipairs(vals) do mx = math.max(mx, v[2] or 0) end
    if mx <= 0 then mx = 1 end
    local n = #vals
    if n == 0 then K.drawText(bb, "No data yet", 32, x, y, w, h, K.GRAY) return end
    local bw = math.floor(w / n)
    local lab = 34
    for i, v in ipairs(vals) do
        local bh = math.floor((h - lab - 34) * (v[2] or 0) / mx)
        local col = type(colors) == "table" and colors[(i - 1) % #colors + 1] or (colors or K.C.blue)
        K.fill(bb, x + (i - 1) * bw + 3, y + h - lab - bh, bw - 6, bh, col)
        if bw > 36 then
            K.drawText(bb, fmt and fmt(v[2]) or K.fmt(v[2], 1), math.min(24, bw - 4), x + (i - 1) * bw, y + h - lab - bh - 32, bw, 30, K.BLACK)
            K.drawText(bb, v[1], math.min(22, math.floor(bw / 2.2) + 8), x + (i - 1) * bw, y + h - lab, bw, lab, K.DARK)
        end
    end
    K.fill(bb, x, y + h - lab, w, 2, K.BLACK)
end
-- line chart of numbers (pts = list of numbers), with min/max labels
function K.lineChart(bb, x, y, w, h, pts, color, fmt, nobg)
    if nobg then K.border(bb, x, y, w, h, 2, K.GRAY) else K.box(bb, x, y, w, h, K.WHITE, K.GRAY, 2) end
    if #pts < 1 then K.drawText(bb, "No data yet", 32, x, y, w, h, K.GRAY) return end
    local mn, mx = math.huge, -math.huge
    for _, v in ipairs(pts) do mn = math.min(mn, v); mx = math.max(mx, v) end
    if mx == mn then mx = mn + 1 end
    local pad = 50
    local function px(i) return x + pad + math.floor((w - 2 * pad) * (#pts == 1 and 0.5 or (i - 1) / (#pts - 1))) end
    local function py(v) return y + pad + math.floor((h - 2 * pad) * (1 - (v - mn) / (mx - mn))) end
    for k = 0, 4 do K.fill(bb, x + pad, y + pad + math.floor((h - 2 * pad) * k / 4), w - 2 * pad, 1, K.LIGHT) end
    for i = 2, #pts do K.line(bb, px(i - 1), py(pts[i - 1]), px(i), py(pts[i]), 5, color or K.C.blue) end
    for i = 1, #pts do K.circle(bb, px(i), py(pts[i]), 7, color or K.C.blue) end
    K.drawTextL(bb, (fmt or K.fmt)(mx), 22, x + 4, y + 8, K.DARK)
    K.drawTextL(bb, (fmt or K.fmt)(mn), 22, x + 4, y + h - 34, K.DARK)
end
-- simple full-screen picture app: paint(bb,x,y,w,h); rows optional
function K.picture(title, color, paint, on_close, rows, tap)
    local G = K.game{ title = title, color = color, paint = paint, tap = tap, on_close = on_close, rows = rows or {} }
    G.show()
    return G
end

-- ---------------------------------------------------------------- drawing canvas
-- RGB canvas widget with stroke callbacks.
-- cb = { start(x, y), move(x0, y0, x1, y1) -> optional dirty {x,y,w,h}, finish(), tap(x, y), undo = steps }
-- With cb.undo, pad:undo() steps back one stroke/tap/clear (pad:snapshot() before other canvas changes).
-- pad.canvas is the Blitbuffer; pad.root must be set to the shown top widget for partial refreshes.
function K.drawpad(w, h, bg, cb)
    local canvas = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
    canvas:paintRectRGB32(0, 0, w, h, (bg or WHITE):getColorRGB32())
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.canvas = canvas
    local rng = function() return b.dimen end
    b.ges_events = {
        PadTouch = { GestureRange:new{ ges = "touch", range = rng } },
        PadPan = { GestureRange:new{ ges = "pan", range = rng } },
        PadHoldPan = { GestureRange:new{ ges = "hold_pan", range = rng } },
        PadPanRel = { GestureRange:new{ ges = "pan_release", range = rng } },
        PadHoldRel = { GestureRange:new{ ges = "hold_release", range = rng } },
        PadHoldPanRel = { GestureRange:new{ ges = "hold_pan_release", range = rng } },
        PadSwipe = { GestureRange:new{ ges = "swipe", range = rng } },
        PadTap = { GestureRange:new{ ges = "tap", range = rng } },
        PadHold = { GestureRange:new{ ges = "hold", range = rng } },
    }
    local last
    -- optional undo (cb.undo = how many steps): the canvas is copied before each stroke/tap and clear
    local hist = {}
    function b:snapshot()
        if not cb.undo or not canvas then return end
        hist[#hist + 1] = canvas:copy()
        if #hist > cb.undo then hist[1]:free(); table.remove(hist, 1) end
    end
    function b:undo()
        local c = table.remove(hist)
        if not c or not canvas then return false end
        canvas:blitFrom(c, 0, 0, 0, 0, w, h); c:free()
        return true
    end
    function b:canUndo() return #hist > 0 end
    local function rel(p) return K.clamp(p.x - b.dimen.x, 0, w - 1), K.clamp(p.y - b.dimen.y, 0, h - 1) end
    function b:dirty(x, y, ww, hh)
        if not self.root then return end
        local r = Geom:new{ x = self.dimen.x + math.max(0, x), y = self.dimen.y + math.max(0, y), w = ww, h = hh }
        UIManager:setDirty(self.root, function() return "fast", r end)
    end
    function b:refreshAll() if self.root then UIManager:setDirty(self.root, function() return "ui", self.dimen end) end end
    local function safe(fn, ...) if fn then local ok, err = pcall(fn, ...); if not ok then logger.err("drawpad:", err) end return err end end
    function b:onPadTouch(_, ges)
        local x, y = rel(ges.pos)
        last = { x, y }
        self:snapshot()
        local r = safe(cb.start, x, y)
        if type(r) == "table" then self:dirty(r[1], r[2], r[3], r[4]) end
        return true
    end
    local function move(_, _, ges)
        if not last then return true end
        local x, y = rel(ges.pos)
        local r = safe(cb.move, last[1], last[2], x, y)
        last = { x, y }
        if type(r) == "table" then b:dirty(r[1], r[2], r[3], r[4]) end
        return true
    end
    b.onPadPan, b.onPadHoldPan = move, move
    local function finish(_, _, ges)
        if last then
            if ges and (ges.end_pos or (ges.pos and ges.ges ~= "tap" and ges.ges ~= "hold")) then move(nil, nil, { pos = ges.end_pos or ges.pos }) end
            last = nil
            safe(cb.finish)
        end
        return true
    end
    b.onPadPanRel, b.onPadHoldRel, b.onPadHoldPanRel, b.onPadSwipe = finish, finish, finish, finish
    function b:onPadTap(_, ges) last = nil; if cb.tap then local x, y = rel(ges.pos); safe(cb.tap, x, y) end safe(cb.finish) return true end
    function b:onPadHold() return true end
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        bb:blitFrom(canvas, x, y, 0, 0, w, h)
        if cb.overlay then pcall(cb.overlay, bb, x, y) end
    end
    function b:clear(c) self:snapshot(); canvas:paintRectRGB32(0, 0, w, h, (c or bg or WHITE):getColorRGB32()) end
    function b:save(app, prefix)
        local dir = K.dataDir(app)
        local path = dir .. "/" .. (prefix or app) .. "-" .. os.date("%Y%m%d-%H%M%S") .. ".png"
        local ok, err = pcall(function() canvas:writePNG(path) end)
        if ok then K.info("Saved:\n" .. path, 4) else K.info("Save failed: " .. tostring(err)) end
        return ok and path
    end
    function b:onCloseWidget()
        for _, c in ipairs(hist) do c:free() end
        hist = {}
        if canvas then canvas:free(); canvas = nil end
    end
    return b
end
-- thick colour stroke segment into a bb, returns dirty rect
function K.stroke(bb, x0, y0, x1, y1, t, color)
    local dx, dy = x1 - x0, y1 - y0
    local n = math.max(1, math.floor(math.max(math.abs(dx), math.abs(dy)) / math.max(1, t / 3)))
    local half = math.floor(t / 2)
    for i = 0, n do
        local x, y = math.floor(x0 + dx * i / n), math.floor(y0 + dy * i / n)
        K.circle(bb, x, y, half, color)
    end
    return { math.min(x0, x1) - t, math.min(y0, y1) - t, math.abs(dx) + 2 * t, math.abs(dy) + 2 * t }
end

-- ---------------------------------------------------------------- location (Open-Meteo geocoding)
-- K.location(app, cb, force): cb({name=, lat=, lon=}) with the saved place, asking (city search) if none/forced.
function K.location(app, cb, force)
    local st = K.settings(app)
    local loc = st:readSetting("location")
    if loc and not force then return cb(loc) end
    K.input("City or place", "e.g. Toronto", function(q)
        K.work("Searching…", function() return K.getJSON("https://geocoding-api.open-meteo.com/v1/search?count=8&name=" .. K.urlencode(q)) end, function(d)
            if not d or not d.results or #d.results == 0 then K.info("Place not found") return end
            local names = {}
            for i, r in ipairs(d.results) do names[i] = r.name .. ", " .. (r.admin1 and (r.admin1 .. ", ") or "") .. (r.country or "") end
            K.choose("Choose place", names, function(i)
                local r = d.results[i]
                loc = { name = r.name, lat = r.latitude, lon = r.longitude, country = r.country_code }
                st:saveSetting("location", loc); st:flush()
                cb(loc)
            end)
        end)
    end)
end

-- ---------------------------------------------------------------- remote image viewer
-- o = { title, color, on_close, sources = { {name, get = function() return url, caption end}, ... } }
-- get() runs inside K.work (network allowed); the image is decoded and scaled to fit, in colour.
function K.imageViewer(o)
    local RenderImage = require("ui/renderimage")
    local L = K.layout(1)
    local IW, IH = L.bw, L.avail - 120
    local idx, img, caption = 1, nil, ""
    local G
    local function free() if img then img:free(); img = nil end end
    local function load()
        local src = o.sources[idx]
        K.work("Loading " .. src[1] .. "…", function()
            local url, cap = src.get()
            if not url then return nil, cap or "no image available" end
            local data, err = K.fetch(url, { Accept = "image/*" })
            if not data then return nil, err end
            local ok, bb = pcall(function() return RenderImage:renderImageData(data, #data, false) end)
            if not ok or not bb then return nil, "could not decode image" end
            local sc = math.min(IW / bb:getWidth(), IH / bb:getHeight())
            if sc ~= 1 then bb = RenderImage:scaleBlitBuffer(bb, math.max(1, math.floor(bb:getWidth() * sc)), math.max(1, math.floor(bb:getHeight() * sc)), true) end
            return bb, cap
        end, function(bb, cap)
            if not bb then K.info("Could not load: " .. tostring(cap)) return end
            free(); img = bb; caption = cap or ""
            G.set(src[1]); G.redraw(true)
        end)
    end
    -- o.auto = seconds: a photo-frame style auto-advance, cycled from its button (off / 1 / 5 / 15 min);
    -- keeps the Kobo awake while on (nobody taps a photo frame)
    local AUTO = { 0, 60, 300, 900 }
    local auto, auto_task = o.auto, nil
    local function autoLabel() return (auto and auto > 0) and ("Auto " .. math.floor(auto / 60) .. "m") or "Auto off" end
    local function setAuto(v)
        local was = auto_task ~= nil
        if auto_task then UIManager:unschedule(auto_task); auto_task = nil end
        auto = v
        if auto and auto > 0 then
            auto_task = function()
                idx = idx % #o.sources + 1; load()
                UIManager:scheduleIn(auto, auto_task)
            end
            UIManager:scheduleIn(auto, auto_task)
            if not was then K.keepAwake(true) end
        elseif was then K.keepAwake(false) end
        if G and G.buttons and G.buttons[1] and G.buttons[1][5] then pcall(K.setBtn, G.buttons[1][5], autoLabel()) end
    end
    local row = { { text = "◀", callback = function() idx = (idx - 2) % #o.sources + 1; load() end },
            { text = "Refresh", callback = load },
            { text = "▶", callback = function() idx = idx % #o.sources + 1; load() end },
            { text = "Choose…", callback = function() local n = {} for i, s in ipairs(o.sources) do n[i] = s[1] end K.choose(o.title, n, function(i) idx = i; load() end) end } }
    if o.auto then
        row[#row + 1] = { text = autoLabel(), callback = function()
            local k = 1
            for i, v in ipairs(AUTO) do if v == (auto or 0) then k = i end end
            setAuto(AUTO[k % #AUTO + 1])
            K.info(auto > 0 and ("Next photo every " .. math.floor(auto / 60) .. " min.") or "Auto-advance off.", 2)
        end }
    end
    G = K.game{ title = o.title, color = o.color, on_close = o.on_close, on_exit = function() setAuto(0); free() end,
        paint = function(bb, x, y, w, h)
            K.fill(bb, x, y, w, IH, o.bg or K.BLACK)
            if img then bb:blitFrom(img, x + math.floor((w - img:getWidth()) / 2), y + math.floor((IH - img:getHeight()) / 2), 0, 0, img:getWidth(), img:getHeight()) end
            K.drawWrapped(bb, caption, 24, x + 10, y + IH + 10, w - 20, K.DARK, false, 1.2)
        end,
        rows = { row } }
    G.set(o.sources[1][1]); G.show()
    load()
    if o.auto then setAuto(o.auto) end
    return G
end

-- K.keepAwake(on, wifi): while something plays with nobody touching the screen (a video, music), keep
-- KOReader's AutoSuspend (default: suspend after 15 idle minutes, which turns Wi-Fi off) and AutoDim
-- from kicking in, and block standby. Counted: every K.keepAwake(true) needs one K.keepAwake(false).
-- wifi=true also asks the Wi-Fi driver to stop power saving (best-effort: a dozing radio stretches
-- long downloads into stalls) and restores it when the last holder lets go.
do
    local holders, wifi_off, task = 0, false, nil
    local function wifiPS(on)
        local v = on and "on" or "off"
        for _, c in ipairs({ "/usr/sbin/iw", "/sbin/iw", "/usr/bin/iw" }) do
            if lfs.attributes(c, "mode") == "file" then os.execute(c .. " dev wlan0 set power_save " .. v .. " >/dev/null 2>&1"); break end
        end
        for _, c in ipairs({ "/sbin/iwconfig", "/usr/sbin/iwconfig", "/usr/bin/iwconfig" }) do
            if lfs.attributes(c, "mode") == "file" then os.execute(c .. " wlan0 power " .. v .. " >/dev/null 2>&1"); break end
        end
        logger.info("ktkit: Wi-Fi power saving", v)
    end
    function K.keepAwake(on, wifi)
        if on then
            holders = holders + 1
            if holders == 1 then
                UIManager:preventStandby()
                task = function()
                    -- the same hook a real touch fires: AutoSuspend/AutoDim restart their idle clocks
                    pcall(function() UIManager.event_hook:execute("InputEvent") end)
                    UIManager:scheduleIn(60, task)
                end
                task()
            end
            if wifi and not wifi_off and Device:isKobo() then wifi_off = true; pcall(wifiPS, false) end
        elseif holders > 0 then
            holders = holders - 1
            if holders == 0 then
                UIManager:allowStandby()
                if task then UIManager:unschedule(task); task = nil end
                if wifi_off then wifi_off = false; pcall(wifiPS, true) end
            end
        end
    end
    K.isAwake = function() return holders > 0 end
end

return K
