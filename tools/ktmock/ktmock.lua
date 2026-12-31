-- ktmock: run a kobotools app headless under plain LuaJIT, with a stand-in for the parts of KOReader
-- the apps use (widgets, UIManager, Blitbuffer, fonts, settings, network = offline).
-- It opens the app, paints it into an RGB frame (text is drawn as grey bars of the right size), taps
-- every button and pokes the board, runs its timers a few times, and reports Lua errors.
--
--   luajit tools/ktmock/ktmock.lua <app> [out.ppm] [taps]
-- Exit status 0 = no errors. This is a smoke test, not KOReader: layouts are approximate and
-- anything a real widget would do on its own (scrolling, keyboards, real networking) is not run.
-- Like KOReader, only the top widget (a dialog, when one is up) takes taps; a gesture goes through the
-- widget tree to the handler whose range holds the point; timers wait for their turn instead of being
-- dropped. Options: KT_MOCK_SEED, KT_MOCK_SCRIPT, KT_MOCK_GESTURES, KT_MOCK_CLOCK (a mock clock),
-- KT_MOCK_TIMER_CAP, KT_MOCK_VERBOSE, KT_MOCK_TRACE (see where each is read). NOTE lines in the report
-- are the mock's warnings (taps that reached a widget under a dialog, a capped timer queue, ...).
local ROOT = arg[0]:match("^(.*)/tools/ktmock/[^/]*$") or "."
local APP, OUT, TAPS = arg[1], arg[2] ~= "" and arg[2] or nil, tonumber(arg[3] or "") or 40
if not APP then io.stderr:write("usage: luajit tools/ktmock/ktmock.lua <app> [out.ppm] [taps]\n") os.exit(2) end
local ffi = require("ffi")

local W, H = tonumber(os.getenv("KT_W") or "") or 1072, tonumber(os.getenv("KT_H") or "") or 1448
local TMP = os.getenv("KT_MOCK_DATA") or ("/tmp/ktmock-" .. APP)
os.execute("mkdir -p '" .. TMP .. "'")

local errors, warnings, unknown = {}, {}, {}
local function err(msg) errors[#errors + 1] = tostring(msg) end
local function addUnknown(what) unknown[what] = (unknown[what] or 0) + 1 end
local notes, noted = {}, {} -- the mock's warnings, always printed as NOTE lines (they don't fail a run)
local function note(msg) if not noted[msg] then noted[msg] = true; notes[#notes + 1] = msg end end

-- ------------------------------------------------------------------ permissive stand-in
local Perm
local perm_mt = {}
perm_mt.__index = function(t, k)
    if k == "__perm" then return true end
    local v = Perm(rawget(t, "__name") .. "." .. tostring(k))
    rawset(t, k, v)
    return v
end
perm_mt.__call = function(t) return Perm(rawget(t, "__name") .. "()") end
perm_mt.__tostring = function(t) return "<mock " .. rawget(t, "__name") .. ">" end
perm_mt.__concat = function(a, b) return tostring(a) .. tostring(b) end
Perm = function(name) return setmetatable({ __name = name }, perm_mt) end

-- ------------------------------------------------------------------ geometry
local Geom = {}
Geom.__index = Geom
function Geom:new(o) o = o or {}; o.x = o.x or 0; o.y = o.y or 0; o.w = o.w or 0; o.h = o.h or 0; return setmetatable(o, Geom) end
function Geom:copy() return Geom:new{ x = self.x, y = self.y, w = self.w, h = self.h } end
function Geom:contains(o) return o.x >= self.x and o.y >= self.y and o.x + (o.w or 0) <= self.x + self.w and o.y + (o.h or 0) <= self.y + self.h end
function Geom:intersectWith(o) return Geom:new{ x = math.max(self.x, o.x), y = math.max(self.y, o.y), w = math.max(0, math.min(self.x + self.w, o.x + o.w) - math.max(self.x, o.x)), h = math.max(0, math.min(self.y + self.h, o.y + o.h) - math.max(self.y, o.y)) } end
function Geom:area() return self.w * self.h end
function Geom:offsetBy(dx, dy) self.x = self.x + dx; self.y = self.y + dy; return self end
function Geom:combine(o) if not o then return self:copy() end local x, y = math.min(self.x, o.x), math.min(self.y, o.y) return Geom:new{ x = x, y = y, w = math.max(self.x + self.w, o.x + o.w) - x, h = math.max(self.y + self.h, o.y + o.h) - y } end
function Geom:notIntersectWith(o) return self:intersectWith(o):area() == 0 end
function Geom:intersectWithRect(o) return self:intersectWith(o) end
function Geom:center() return { x = self.x + self.w / 2, y = self.y + self.h / 2 } end
setmetatable(Geom, { __index = function(_, k) addUnknown("Geom." .. k) return function() return Geom:new{} end end })

-- ------------------------------------------------------------------ colours and Blitbuffer
local Color8_mt, RGB_mt = {}, {}
local function Color8(v) return setmetatable({ a = v, kind8 = true }, Color8_mt) end
local function RGB32(r, g, b, a) return setmetatable({ r = r, g = g, b = b, alpha = a or 255 }, RGB_mt) end
Color8_mt.__index = { getColorRGB32 = function(c) return RGB32(c.a, c.a, c.a) end, getColor8 = function(c) return c end }
Color8_mt.__eq = function(a, b) return a.a == b.a end
RGB_mt.__index = { getColorRGB32 = function(c) return c end, getColor8 = function(c) return Color8(math.floor(0.3 * c.r + 0.59 * c.g + 0.11 * c.b)) end }
RGB_mt.__eq = function(a, b) return a.r == b.r and a.g == b.g and a.b == b.b end
local function rgbOf(c)
    if type(c) ~= "table" then return 0, 0, 0 end
    if c.kind8 then return c.a, c.a, c.a end
    return c.r or 0, c.g or 0, c.b or 0
end

local BB = {}
BB.__index = function(t, k)
    local v = rawget(BB, k)
    if v then return v end
    addUnknown("bb:" .. k)
    return function() end
end
local function newBB(w, h)
    w, h = math.max(1, math.floor(w or 1)), math.max(1, math.floor(h or 1))
    local b = { w = w, h = h, px = ffi.new("uint8_t[?]", w * h * 3) }
    ffi.fill(b.px, w * h * 3, 255)
    return setmetatable(b, BB)
end
function BB:getWidth() return self.w end
function BB:getHeight() return self.h end
function BB:free() end
function BB:fill(c) self:paintRect(0, 0, self.w, self.h, c) end
function BB:paintRect(x, y, w, h, c)
    x, y, w, h = math.floor(x or 0), math.floor(y or 0), math.floor(w or 0), math.floor(h or 0)
    local r, g, b = rgbOf(c)
    local x0, y0, x1, y1 = math.max(0, x), math.max(0, y), math.min(self.w, x + w), math.min(self.h, y + h)
    for yy = y0, y1 - 1 do
        local row = yy * self.w * 3
        for xx = x0, x1 - 1 do
            local o = row + xx * 3
            self.px[o], self.px[o + 1], self.px[o + 2] = r, g, b
        end
    end
end
BB.paintRectRGB32 = BB.paintRect
function BB:paintBorder(x, y, w, h, t, c)
    t = math.max(1, math.floor(t or 1))
    self:paintRect(x, y, w, t, c); self:paintRect(x, y + h - t, w, t, c)
    self:paintRect(x, y, t, h, c); self:paintRect(x + w - t, y, t, h, c)
end
BB.paintBorderRGB32 = BB.paintBorder
BB.paintRoundedRect = BB.paintRect
BB.paintRoundedRectRGB32 = BB.paintRect
function BB:paintCircle(cx, cy, r, c) self:paintRect(cx - r, cy - r, 2 * r, 2 * r, c) end
function BB:setPixel(x, y, c) self:paintRect(x, y, 1, 1, c) end
BB.setPixelColor = BB.setPixel
function BB:getPixel(x, y)
    x, y = math.floor(x), math.floor(y)
    if x < 0 or y < 0 or x >= self.w or y >= self.h then return Color8(255) end
    local o = (y * self.w + x) * 3
    return RGB32(self.px[o], self.px[o + 1], self.px[o + 2])
end
function BB:blitFrom(src, dx, dy, sx, sy, w, h)
    if type(src) ~= "table" or not src.px then return end
    dx, dy, sx, sy = math.floor(dx or 0), math.floor(dy or 0), math.floor(sx or 0), math.floor(sy or 0)
    w, h = math.floor(w or src.w), math.floor(h or src.h)
    for j = 0, h - 1 do
        local syy, dyy = sy + j, dy + j
        if syy >= 0 and syy < src.h and dyy >= 0 and dyy < self.h then
            for i = 0, w - 1 do
                local sxx, dxx = sx + i, dx + i
                if sxx >= 0 and sxx < src.w and dxx >= 0 and dxx < self.w then
                    local so, d = (syy * src.w + sxx) * 3, (dyy * self.w + dxx) * 3
                    self.px[d], self.px[d + 1], self.px[d + 2] = src.px[so], src.px[so + 1], src.px[so + 2]
                end
            end
        end
    end
end
BB.alphablitFrom = BB.blitFrom
BB.pmulalphablitFrom = BB.blitFrom
BB.colorblitFrom = function() end
BB.colorblitFromRGB32 = function() end
function BB:invertRect(x, y, w, h)
    for yy = math.max(0, y), math.min(self.h, y + h) - 1 do
        for xx = math.max(0, x), math.min(self.w, x + w) - 1 do
            local o = (yy * self.w + xx) * 3
            self.px[o], self.px[o + 1], self.px[o + 2] = 255 - self.px[o], 255 - self.px[o + 1], 255 - self.px[o + 2]
        end
    end
end
BB.lightenRect = function() end
BB.darkenRect = function() end
BB.dimRect = function() end
function BB:copy() local b = newBB(self.w, self.h); ffi.copy(b.px, self.px, self.w * self.h * 3); return b end
function BB:getType() return 5 end
function BB:writePPM(path)
    local f = io.open(path, "wb")
    f:write(string.format("P6\n%d %d\n255\n", self.w, self.h))
    f:write(ffi.string(self.px, self.w * self.h * 3))
    f:close()
end

-- KOReader's 16 e-ink greys: COLOR_GRAY_1..E by their hex digit, except C, A and 8, which are named
-- COLOR_LIGHT_GRAY, COLOR_GRAY and COLOR_DARK_GRAY (so COLOR_GRAY_C, _A and _8 are nil there)
local Blitbuffer = {
    COLOR_BLACK = Color8(0), COLOR_WHITE = Color8(255), COLOR_GRAY = Color8(0xAA), COLOR_LIGHT_GRAY = Color8(0xCC),
    COLOR_DARK_GRAY = Color8(0x88), COLOR_GRAY_E = Color8(0xEE), COLOR_GRAY_D = Color8(0xDD), COLOR_GRAY_B = Color8(0xBB),
    COLOR_GRAY_9 = Color8(0x99), COLOR_GRAY_3 = Color8(0x33), COLOR_GRAY_7 = Color8(0x77), COLOR_GRAY_5 = Color8(0x55),
    COLOR_GRAY_6 = Color8(0x66), COLOR_GRAY_4 = Color8(0x44), COLOR_GRAY_2 = Color8(0x22), COLOR_GRAY_1 = Color8(0x11),
    TYPE_BB8 = 1, TYPE_BBRGB24 = 4, TYPE_BBRGB32 = 5, TYPE_BB8A = 2,
    Color8 = Color8, ColorRGB32 = RGB32, ColorRGB24 = function(r, g, b) return RGB32(r, g, b) end, Color8A = function(v) return Color8(v) end,
    new = function(w, h) return newBB(w, h) end,
    isColor8 = function(c) return type(c) == "table" and c.kind8 == true end,
    gray = function(f) return Color8(math.floor(255 * (1 - f))) end,
}
setmetatable(Blitbuffer, { __index = function(_, k)
    addUnknown("Blitbuffer." .. k)
    if k:match("^COLOR_") then
        -- still a grey, so the run goes on, but KOReader has no such colour: there it reads as nil
        note("Blitbuffer." .. k .. " is not a KOReader colour (nil on the Kobo); drew it grey")
        return Color8(128)
    end
    return function() return newBB(1, 1) end
end })

-- ------------------------------------------------------------------ text sizes
local function ulen(s) local _, n = tostring(s or ""):gsub("[^\128-\191]", "") return n end
local function faceSize(face) return type(face) == "table" and (face.size or face.orig_size) or 24 end
local function textW(text, face) return math.floor(ulen(text) * faceSize(face) * 0.55 + 0.5) end
local function drawTextBar(bb, x, y, w, h, color)
    if not bb or not bb.px then return end
    local r, g, b = rgbOf(color or Color8(0))
    -- a light bar where the text would be: shows layout without a font engine
    local c = RGB32(math.floor(r + (255 - r) * 0.55), math.floor(g + (255 - g) * 0.55), math.floor(b + (255 - b) * 0.55))
    bb:paintRect(x, y + math.floor(h * 0.25), w, math.max(1, math.floor(h * 0.5)), c)
end

-- ------------------------------------------------------------------ widgets
local tappables = {}  -- {x,y,w,h, fn, label, win}
-- KOReader's containers move their dimen in place when painted (gesture ranges often hold that very
-- Geom), so do the same: keep the table, set its position (and size when given).
local function placeAt(self, x, y, w, h)
    local d = rawget(self, "dimen")
    if type(d) == "table" and not rawget(d, "__name") then
        d.x, d.y = x, y
        if w then d.w, d.h = w, h end
    else
        self.dimen = Geom:new{ x = x, y = y, w = w or (type(d) == "table" and d.w) or 0, h = h or (type(d) == "table" and d.h) or 0 }
    end
    return self.dimen
end
local shown = {}      -- widget stack (UIManager)
local Widget = {}
Widget.__index = Widget
function Widget:extend(o) o = o or {}; o.__index = o; return setmetatable(o, self) end
function Widget:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self
    if o.init then
        local ok, e = pcall(o.init, o)
        if not ok then err("init: " .. tostring(e)) end
    end
    return o
end
function Widget:getSize()
    if self.dimen and self.dimen.w then return Geom:new{ w = self.dimen.w, h = self.dimen.h } end
    if self[1] and self[1].getSize then return self[1]:getSize() end
    return Geom:new{ w = self.width or 0, h = self.height or 0 }
end
function Widget:paintTo(bb, x, y)
    placeAt(self, x, y)
    if self[1] and type(self[1]) == "table" and self[1].paintTo then self[1]:paintTo(bb, x, y) end
end
function Widget:free() end
function Widget:onClose() return true end
function Widget:handleEvent() return false end
function Widget:setText(t) self.text = t end
function Widget:getHeight() return self:getSize().h end
function Widget:getWidth() return self:getSize().w end
function Widget:clear() for i = #self, 1, -1 do self[i] = nil end end
function Widget:resetLayout() end
function Widget:refresh() end
function Widget:update() end
function Widget:setDirty() end
function Widget:registerTouchZones() end
function Widget:onShow() end
function Widget:getDimen() return self:getSize() end
Widget.__perm_widget = true
-- unknown fields read as nil (widget options are plain fields); a missing method then fails loudly
-- in the report as "attempt to call", which points at a gap in this mock or a real bug.

local function class(name, base)
    local c = (base or Widget):extend{ __name = name }
    return c
end

local WidgetContainer = class("WidgetContainer")
local InputContainer = class("InputContainer")
local FrameContainer = class("FrameContainer")
function FrameContainer:getSize()
    local s = self[1] and self[1].getSize and self[1]:getSize() or Geom:new{}
    local pad = (self.padding or 5) * 2 + (self.margin or 0) * 2 + (self.bordersize or 2) * 2
    return Geom:new{ w = self.width or (s.w + pad), h = self.height or (s.h + pad) }
end
function FrameContainer:paintTo(bb, x, y)
    local s = self:getSize()
    placeAt(self, x, y, s.w, s.h)
    if self.background then bb:paintRect(x, y, s.w, s.h, self.background) end
    if (self.bordersize or 2) > 0 then bb:paintBorder(x, y, s.w, s.h, self.bordersize or 2, self.color or Blitbuffer.COLOR_BLACK) end
    local off = (self.padding or 5) + (self.margin or 0) + (self.bordersize or 2)
    if self[1] and self[1].paintTo then self[1]:paintTo(bb, x + (self.padding_left or off), y + (self.padding_top or off)) end
    if self.invert then bb:invertRect(x, y, s.w, s.h) end
end
local CenterContainer = class("CenterContainer")
function CenterContainer:paintTo(bb, x, y)
    local d = placeAt(self, x, y)
    local c = self[1]
    if c and c.paintTo then
        local s = c:getSize()
        c:paintTo(bb, x + math.floor(((d.w or s.w) - s.w) / 2), y + math.floor(((d.h or s.h) - s.h) / 2))
    end
end
local LeftContainer = class("LeftContainer")
function LeftContainer:paintTo(bb, x, y)
    local d = placeAt(self, x, y)
    local c = self[1]
    if c and c.paintTo then local s = c:getSize(); c:paintTo(bb, x, y + math.floor(((d.h or s.h) - s.h) / 2)) end
end
local RightContainer = class("RightContainer")
function RightContainer:paintTo(bb, x, y)
    local d = placeAt(self, x, y)
    local c = self[1]
    if c and c.paintTo then local s = c:getSize(); c:paintTo(bb, x + (d.w or s.w) - s.w, y + math.floor(((d.h or s.h) - s.h) / 2)) end
end
local TopContainer = class("TopContainer")
function TopContainer:paintTo(bb, x, y)
    local d = placeAt(self, x, y)
    local c = self[1]
    if c and c.paintTo then local s = c:getSize(); c:paintTo(bb, x + math.floor(((d.w or s.w) - s.w) / 2), y) end
end
local VerticalGroup = class("VerticalGroup")
function VerticalGroup:getSize()
    local w, h = 0, 0
    for _, c in ipairs(self) do if type(c) == "table" and c.getSize then local s = c:getSize(); w = math.max(w, s.w or 0); h = h + (s.h or 0) end end
    return Geom:new{ w = w, h = h }
end
function VerticalGroup:paintTo(bb, x, y)
    local s = self:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
    local yy = y
    for _, c in ipairs(self) do
        if type(c) == "table" and c.getSize then
            local cs = c:getSize()
            local xx = x
            if self.align ~= "left" then xx = x + math.floor((s.w - cs.w) / 2) end
            if c.paintTo then c:paintTo(bb, xx, yy) end
            yy = yy + (cs.h or 0)
        end
    end
end
local HorizontalGroup = class("HorizontalGroup")
function HorizontalGroup:getSize()
    local w, h = 0, 0
    for _, c in ipairs(self) do if type(c) == "table" and c.getSize then local s = c:getSize(); h = math.max(h, s.h or 0); w = w + (s.w or 0) end end
    return Geom:new{ w = w, h = h }
end
function HorizontalGroup:paintTo(bb, x, y)
    local s = self:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
    local xx = x
    for _, c in ipairs(self) do
        if type(c) == "table" and c.getSize then
            local cs = c:getSize()
            if c.paintTo then c:paintTo(bb, xx, y + math.floor((s.h - cs.h) / 2)) end
            xx = xx + (cs.w or 0)
        end
    end
end
local OverlapGroup = class("OverlapGroup")
function OverlapGroup:paintTo(bb, x, y) for _, c in ipairs(self) do if type(c) == "table" and c.paintTo then c:paintTo(bb, x, y) end end end
local VerticalSpan = class("VerticalSpan")
function VerticalSpan:getSize() return Geom:new{ w = 0, h = self.width or 0 } end
function VerticalSpan:paintTo() end
local HorizontalSpan = class("HorizontalSpan")
function HorizontalSpan:getSize() return Geom:new{ w = self.width or 0, h = 0 } end
function HorizontalSpan:paintTo() end
local LineWidget = class("LineWidget")
function LineWidget:paintTo(bb, x, y) local d = self.dimen or Geom:new{}; bb:paintRect(x, y, d.w or 0, d.h or 1, self.background or Blitbuffer.COLOR_BLACK) end

local TextWidget = class("TextWidget")
function TextWidget:getSize()
    local w = textW(self.text, self.face)
    if self.max_width then w = math.min(w, self.max_width) end
    return Geom:new{ w = w, h = math.floor(faceSize(self.face) * 1.4) }
end
function TextWidget:updateSize()
    local s = self:getSize()
    self._length, self._height, self._baseline_h = s.w, s.h, math.floor(s.h * 0.8)
    self._is_empty = (self.text or "") == ""
    self.use_xtext = false
    self._text_to_draw = self.text
end
function TextWidget:paintTo(bb, x, y)
    local s = self:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
    drawTextBar(bb, x, y, s.w, s.h, self.fgcolor)
end
function TextWidget:setText(t) self.text = t end
function TextWidget:getWidth() return self:getSize().w end
function TextWidget:setMaxWidth(w) self.max_width = w end
local TextBoxWidget = class("TextBoxWidget")
function TextBoxWidget:getSize()
    local fs = faceSize(self.face)
    local w = self.width or 400
    local per = math.max(1, math.floor(w / (fs * 0.55)))
    local lines = 0
    for line in (tostring(self.text or "") .. "\n"):gmatch("([^\n]*)\n") do lines = lines + math.max(1, math.ceil(ulen(line) / per)) end
    return Geom:new{ w = w, h = self.height or math.floor(lines * fs * 1.4) }
end
function TextBoxWidget:paintTo(bb, x, y)
    local s = self:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
    local fs = math.floor(faceSize(self.face) * 1.4)
    for yy = y, y + s.h - fs, fs do drawTextBar(bb, x, yy, s.w, fs, self.fgcolor) end
end
local ScrollTextWidget = class("ScrollTextWidget", TextBoxWidget)

local Button = class("Button")
function Button:init()
    self.frame = self.frame or { invert = false }
    if self.text then self.label_widget = TextWidget:new{ text = self.text, face = { size = self.text_font_size or 20 } } end
end
function Button:getSize() return Geom:new{ w = self.width or (textW(self.text or "", { size = self.text_font_size or 20 }) + 40), h = self.height or 60 } end
function Button:paintTo(bb, x, y)
    local s = self:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
    if self.background then bb:paintRect(x, y, s.w, s.h, self.background) end
    bb:paintBorder(x, y, s.w, s.h, self.bordersize or 2, Blitbuffer.COLOR_BLACK)
    local tw = textW(self.text or (self.icon and "ic") or "", { size = self.text_font_size or 20 })
    drawTextBar(bb, x + math.floor((s.w - math.min(tw, s.w)) / 2), y + math.floor(s.h / 2 - 15), math.min(tw, s.w), 30, Blitbuffer.COLOR_BLACK)
    if self.frame and self.frame.invert then bb:invertRect(x, y, s.w, s.h) end
    if self.callback and self.enabled ~= false then tappables[#tappables + 1] = { x = x, y = y, w = s.w, h = s.h, fn = self.callback, hold = self.hold_callback, label = "button " .. tostring(self.text or self.icon) } end
end
function Button:setText(t, w) self.text = t; if w then self.width = w end end
function Button:enable() self.enabled = true end
function Button:disable() self.enabled = false end
function Button:enableDisable(b) self.enabled = b end
function Button:setIcon(i) self.icon = i end
function Button:onTapSelectButton() if self.callback then self.callback() end return true end

local ButtonTable = class("ButtonTable")
function ButtonTable:init()
    self.vg = VerticalGroup:new{}
    self.button_by_id = {}
    for _, row in ipairs(self.buttons or {}) do
        local hg = HorizontalGroup:new{}
        local n = #row
        for _, b in ipairs(row) do
            local btn = Button:new{ text = b.text, callback = b.callback, width = math.floor((self.width or W - 80) / math.max(1, n)), height = 70, enabled = b.enabled }
            if b.id then self.button_by_id[b.id] = btn end
            hg[#hg + 1] = btn
        end
        self.vg[#self.vg + 1] = hg
    end
    self[1] = self.vg
end
function ButtonTable:getButtonById(id) return self.button_by_id[id] end

local IconButton = class("IconButton", Button)
local ImageWidget = class("ImageWidget")
function ImageWidget:getSize() return Geom:new{ w = self.width or 100, h = self.height or 100 } end
function ImageWidget:paintTo(bb, x, y) local s = self:getSize(); bb:paintRect(x, y, s.w, s.h, Color8(0xAA)) end
local ProgressWidget = class("ProgressWidget")
function ProgressWidget:getSize() return Geom:new{ w = self.width or 200, h = self.height or 20 } end
function ProgressWidget:setPercentage(p) self.percentage = p end
function ProgressWidget:paintTo(bb, x, y) local s = self:getSize(); bb:paintBorder(x, y, s.w, s.h, 2, Color8(0)); bb:paintRect(x, y, math.floor(s.w * (self.percentage or 0)), s.h, Color8(0x55)) end

-- dialogs: shown full-width boxes with their text and buttons. Like KOReader: a ConfirmBox always has
-- OK and Cancel and closes itself after either (unless keep_dialog_open); an InfoMessage closes on a tap
-- anywhere (calling dismiss_callback) and, with KT_MOCK_CLOCK, after its timeout; a TextViewer has a Close button; a
-- Notification is a toast (it takes no input) that goes after its timeout (2 s by default).
local UIMgr = {} -- UIMgr.m = UIManager, set below
local function dialogClass(name)
    local c = class(name)
    if name == "Notification" then c.toast = true end
    function c:init()
        local btns = {}
        local confirm = name == "ConfirmBox"
        if confirm then
            -- KOReader's order of the two buttons: Cancel, then OK
            btns[#btns + 1] = { text = self.cancel_text or "Cancel", callback = function() if self.cancel_callback then self.cancel_callback() end UIMgr.m:close(self) end }
            btns[#btns + 1] = { text = self.ok_text or "OK", callback = function() if self.ok_callback then self.ok_callback() end if not self.keep_dialog_open then UIMgr.m:close(self) end end }
        else
            if self.ok_callback or self.ok_text then btns[#btns + 1] = { text = self.ok_text or "OK", callback = function() if self.ok_callback then self.ok_callback() end end } end
            if self.cancel_callback or self.cancel_text then btns[#btns + 1] = { text = self.cancel_text or "Cancel", callback = function() if self.cancel_callback then self.cancel_callback() end end } end
        end
        if name == "TextViewer" and not self.buttons_table then btns[#btns + 1] = { text = "Close", callback = function() self:onClose() end } end
        local list = {}
        if type(self.buttons) == "table" then
            for _, row in ipairs(self.buttons) do
                if type(row) == "table" then
                    if row.text then list[#list + 1] = { row } else list[#list + 1] = row end
                end
            end
        end
        if #btns > 0 then list[#list + 1] = btns end
        local vg = VerticalGroup:new{ TextBoxWidget:new{ text = tostring(self.text or self.title or ""), width = W - 160, face = { size = 24 } } }
        if self.input ~= nil or name == "InputDialog" then vg[#vg + 1] = TextWidget:new{ text = "[" .. tostring(self.input or "") .. "]", face = { size = 26 } } end
        if #list > 0 then vg[#vg + 1] = ButtonTable:new{ buttons = list, width = W - 160 } end
        self[1] = FrameContainer:new{ background = Color8(0xF4), bordersize = 3, padding = 20, vg }
        self.dimen = nil
    end
    function c:getInputText() return self.input or "" end
    function c:getInputValue() return tonumber(self.input) end
    function c:getFields()
        local out = {}
        for i, f in ipairs(self.fields or {}) do out[i] = f.text or "" end
        return out
    end
    function c:onShowKeyboard() end
    function c:onCloseKeyboard() end
    function c:addTextToInput(t) self.input = (self.input or "") .. t end
    function c:setInputText(t) self.input = t end
    function c:paintTo(bb, x, y)
        local s = self[1]:getSize()
        if name == "InfoMessage" then
            local me = self
            tappables[#tappables + 1] = { x = 0, y = 0, w = W, h = H, label = "infomessage (tap to close)", fn = function() me:onTapClose() end }
        end
        self[1]:paintTo(bb, math.floor((W - s.w) / 2), math.floor((H - s.h) / 2))
    end
    if name == "InfoMessage" or name == "Notification" then
        function c:onShow()
            local t = self.timeout
            if name == "Notification" and t == nil then t = 2 end
            -- only with the mock clock: without it every pending timer runs at the next round, so the
            -- message would be gone before a test could look at it
            if t and UIMgr.clock then local me = self UIMgr.m:scheduleIn(t, function() UIMgr.m:close(me) end) end
            return true
        end
        function c:onTapClose()
            if self.dismiss_callback then self.dismiss_callback() end
            UIMgr.m:close(self)
            return true
        end
    end
    if name == "TextViewer" then function c:onClose() UIMgr.m:close(self) if self.close_callback then self.close_callback() end return true end end
    return c
end
local InfoMessage = dialogClass("InfoMessage")
local ConfirmBox = dialogClass("ConfirmBox")
local InputDialog = dialogClass("InputDialog")
local MultiInputDialog = dialogClass("MultiInputDialog")
local ButtonDialog = dialogClass("ButtonDialog")
local TextViewer = dialogClass("TextViewer")
local Notification = dialogClass("Notification")
local ImageViewer = dialogClass("ImageViewer")

-- Menu: a full-screen list; items become tappables
local Menu = class("Menu")
function Menu:init() self.page = 1 end
function Menu:getSize() return Geom:new{ w = self.width or W, h = self.height or H } end
function Menu:switchItemTable(title, items) if title then self.title = title end if items then self.item_table = items end self.page = 1 end
function Menu:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = W, h = H }
    bb:paintRect(x, y, W, H, Color8(255))
    bb:paintRect(x, y, W, 100, Color8(0xDD))
    drawTextBar(bb, x + 30, y + 30, textW(self.title or "", { size = 30 }), 40, Color8(0))
    local per = self.items_per_page or 10
    local rh = math.floor((H - 200) / per)
    local first = (self.page - 1) * per
    for i = 1, per do
        local it = (self.item_table or {})[first + i]
        if not it then break end
        local yy = y + 100 + (i - 1) * rh
        bb:paintRect(x, yy + rh - 1, W, 1, Color8(0xCC))
        drawTextBar(bb, x + 30, yy + 10, math.min(W - 60, textW(it.text or "", { size = 26 })), rh - 20, it.dim and Color8(0x88) or Color8(0))
        local me = self
        tappables[#tappables + 1] = { x = x, y = yy, w = W, h = rh, label = "menu item " .. tostring(it.text), fn = function()
            if me.onMenuSelect then me:onMenuSelect(it) elseif it.callback then it.callback() end
        end }
    end
    local me = self
    if #(self.item_table or {}) > first + per then
        tappables[#tappables + 1] = { x = W - 200, y = H - 90, w = 200, h = 90, label = "menu next page", fn = function() me.page = me.page + 1 end }
    end
    if self.close_callback then tappables[#tappables + 1] = { x = W - 100, y = 0, w = 100, h = 100, label = "menu close", fn = self.close_callback } end
end
function Menu:onClose() if self.close_callback then self.close_callback() end return true end
function Menu:onNextPage() self.page = self.page + 1 return true end
function Menu:updateItems() end

local TitleBar = class("TitleBar")
function TitleBar:init() end
function TitleBar:getSize() return Geom:new{ w = self.width or W, h = 100 } end
function TitleBar:paintTo(bb, x, y) bb:paintRect(x, y, self.width or W, 100, Color8(0xDD)); drawTextBar(bb, x + 30, y + 30, textW(self.title or "", { size = 30 }), 40, Color8(0))
    if self.close_callback then tappables[#tappables + 1] = { x = x + (self.width or W) - 100, y = y, w = 100, h = 100, label = "title close", fn = self.close_callback } end
end
function TitleBar:setTitle(t) self.title = t end
function TitleBar:setSubTitle(t) self.subtitle = t end

local GestureRange = {}
GestureRange.__index = GestureRange
function GestureRange:new(o) return setmetatable(o or {}, GestureRange) end
-- like KOReader's: the gesture kind, the range (a Geom or a function returning one) holding the point,
-- and the direction must all fit. A range function that returns nothing would crash KOReader.
function GestureRange:match(ges)
    if type(ges) ~= "table" then return true end
    if self.ges and ges.ges and self.ges ~= ges.ges then return false end
    if self.range and ges.pos then
        local r = self.range
        if type(r) == "function" then r = r() end
        if type(r) ~= "table" then return false, "range" end
        local x, y = ges.pos.x or 0, ges.pos.y or 0
        if x < (r.x or 0) or y < (r.y or 0) or x > (r.x or 0) + (r.w or 0) or y > (r.y or 0) + (r.h or 0) then return false end
    end
    if self.direction and ges.direction and self.direction ~= ges.direction then return false end
    return true
end

-- ------------------------------------------------------------------ UIManager
-- ------------------------------------------------------------------ clock
-- KT_MOCK_CLOCK=<seconds>: a mock wall clock, for apps that show rates, history or "today". It starts at
-- KT_MOCK_CLOCK_START (seconds since the epoch; default: the real time now), moves on that many seconds
-- at each tap or press, and jumps to a timer's due time when the timer runs. os.time(), os.date(),
-- socket.gettime(), ffi/util gettime(), ui/time and UIManager:getTime() all read it. Unset: real time.
local CLOCK_STEP = tonumber(os.getenv("KT_MOCK_CLOCK") or "")
local clock_now = CLOCK_STEP and (tonumber(os.getenv("KT_MOCK_CLOCK_START") or "") or os.time()) or nil
local clock_start = clock_now
local real_time, real_date = os.time, os.date
if clock_now then
    os.time = function(t) if t == nil then return math.floor(clock_now) end return real_time(t) end
    os.date = function(fmt, t) if t == nil then t = math.floor(clock_now) end return real_date(fmt, t) end
end
UIMgr.clock = clock_now ~= nil
-- ui/time: KOReader's fixed-point time (integer microseconds). Monotonic time counts from the mock's
-- start (CPU time without the mock clock, which is close to wall time for this single-threaded run).
local uitime = { }
local function mono_s() if clock_now then return clock_now - clock_start end return os.clock() end
function uitime.s(x) return math.floor(x * 1e6 + 0.5) end
function uitime.ms(x) return math.floor(x * 1e3 + 0.5) end
function uitime.us(x) return math.floor(x + 0.5) end
function uitime.to_s(f) return f / 1e6 end
function uitime.to_ms(f) return f / 1e3 end
function uitime.to_us(f) return f end
uitime.to_number = uitime.to_s
function uitime.monotonic() return uitime.s(mono_s()) end
uitime.now, uitime.boottime, uitime.monotonic_coarse, uitime.boottime_or_realtime_coarse = uitime.monotonic, uitime.monotonic, uitime.monotonic, uitime.monotonic
function uitime.realtime() return uitime.s(clock_now or real_time()) end
uitime.realtime_coarse = uitime.realtime
function uitime.since(f) return uitime.monotonic() - f end
function uitime.split_s_us(f) local s = math.floor(f / 1e6) return s, f - s * 1e6 end
function uitime.timeval(tv) return uitime.s((tv.sec or 0) + (tv.usec or 0) / 1e6) end
function uitime.format_time(f) return string.format("%.3f", f / 1e6) end
setmetatable(uitime, { __index = function(_, k) addUnknown("time." .. k) return function() return 0 end end })

-- timers: KOReader runs each one at its due time and keeps the ones not due yet. Here a "round" runs
-- what is due (with the mock clock: everything up to the next due time; without it: every pending
-- timer, as before). Timers left after a tap's rounds wait for the next tap (they used to be dropped).
local scheduled = {}
local timer_seq, timer_vt = 0, 0 -- order of scheduling; virtual time of the queue without the mock clock
local running_batch = {}
local TIMER_CAP = tonumber(os.getenv("KT_MOCK_TIMER_CAP") or "") or 1000
local UIManager = { _now = 0 }
UIMgr.m = UIManager
function UIManager:show(w)
    if type(w) ~= "table" then return end
    shown[#shown + 1] = w
    if w.onShow then pcall(w.onShow, w) end
end
function UIManager:close(w)
    for i = #shown, 1, -1 do if shown[i] == w then table.remove(shown, i) end end
    if type(w) == "table" and w.onCloseWidget then pcall(w.onCloseWidget, w) end
end
function UIManager:setDirty() end
function UIManager:scheduleIn(secs, fn, ...)
    local n, a = select("#", ...), { ... }
    timer_seq = timer_seq + 1
    local due = (clock_now or timer_vt) + math.max(0, tonumber(secs) or 0)
    scheduled[#scheduled + 1] = { due = due, seq = timer_seq, fn = function() return fn((table.unpack or unpack)(a, 1, n)) end, orig = fn }
end
function UIManager:schedule(t, fn, ...) return self:scheduleIn(uitime.to_s((tonumber(t) or 0) - uitime.monotonic()), fn, ...) end -- t: ui/time
function UIManager:nextTick(fn, ...) return self:scheduleIn(0, fn, ...) end
function UIManager:tickAfterNext(fn, ...) -- like KOReader: one tick later than nextTick; returns what to unschedule
    local n, a = select("#", ...), { ... }
    local f = function() self:nextTick(fn, (table.unpack or unpack)(a, 1, n)) end
    self:nextTick(f)
    return f
end
function UIManager:unschedule(fn)
    for i = #scheduled, 1, -1 do if scheduled[i].orig == fn then table.remove(scheduled, i) end end
    for _, t in ipairs(running_batch) do if t.orig == fn then t.cancelled = true end end -- not run yet in this round
end
function UIManager:forceRePaint() end
function UIManager:waitForVSync() end
function UIManager:getTopmostVisibleWidget() return shown[#shown] end
function UIManager:getTopWidget() return shown[#shown] end
function UIManager:isWidgetShown(w) for _, s in ipairs(shown) do if s == w then return true end end return false end
function UIManager:preventStandby() end
function UIManager:allowStandby() end
function UIManager:quit() end
function UIManager:broadcastEvent() end
function UIManager:sendEvent() end
function UIManager:askForRestart() end
function UIManager:setIgnoreTouchInput() end
function UIManager:discardEvents() end
function UIManager:getTime() return uitime.monotonic() end
function UIManager:getElapsedTimeSinceBoot() return uitime.monotonic() end
setmetatable(UIManager, { __index = function(_, k) addUnknown("UIManager:" .. k) return function() end end })

-- ------------------------------------------------------------------ device, fonts, settings, storage
local Screen = {
    getWidth = function() return W end, getHeight = function() return H end,
    getSize = function() return Geom:new{ w = W, h = H } end, scaleBySize = function(_, v) return math.floor(v + 0.5) end,
    scaleByDPI = function(_, v) return v end, getDPI = function() return 300 end, isColorEnabled = function() return true end,
    isColorScreen = function() return true end, getScreenMode = function() return "portrait" end, getRotationMode = function() return 0 end,
    bb = newBB(1, 1), setRotationMode = function() end, refreshFull = function() end, refreshPartial = function() end,
}
setmetatable(Screen, { __index = function(_, k) addUnknown("Screen:" .. k) return function() return 0 end end })
local powerd = setmetatable({ getCapacity = function() return 77 end, isCharging = function() return false end, frontlightIntensity = function() return 10 end,
    fl_min = 0, fl_max = 100 }, { __index = function(_, k) addUnknown("powerd:" .. k) return function() return 0 end end })
local Device = setmetatable({ screen = Screen, powerd = powerd, model = "Kobo_spaColour", input = Perm("input"),
    isKobo = function() return true end, isEmulator = function() return false end, hasColorScreen = function() return true end,
    hasFrontlight = function() return true end, hasNaturalLight = function() return true end, hasKeys = function() return false end,
    hasWifiToggle = function() return true end, isTouchDevice = function() return true end, hasKeyboard = function() return false end,
    canPowerOff = function() return true end, canReboot = function() return true end, getPowerDevice = function() return powerd end,
    home_dir = TMP, canToggleChargingLED = function() return false end, isAndroid = function() return false end,
    canUseWAL = function() return false end, hasEinkScreen = function() return true end, hasLightLevelFallback = function() return false end,
}, { __index = function(_, k) addUnknown("Device:" .. k) return function() return false end end })

local Font = { getFace = function(_, name, size) return { size = size or 20, orig_size = size or 20, name = name, getFallbackFont = function() return {} end } end,
    fontmap = {}, sizemap = {} }
setmetatable(Font, { __index = function(_, k) addUnknown("Font." .. k) return function() return {} end end })

local function serialize(v, ind)
    ind = ind or ""
    local t = type(v)
    if t == "number" or t == "boolean" then return tostring(v) end
    if t == "string" then return string.format("%q", v) end
    if t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            local kk = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", tostring(k)) .. "]")
            local sv = serialize(val, ind .. "  ")
            if sv then parts[#parts + 1] = ind .. "  " .. kk .. " = " .. sv end
        end
        return "{\n" .. table.concat(parts, ",\n") .. "\n" .. ind .. "}"
    end
    return nil -- functions, cdata: dropped like LuaSettings would fail to write them
end
local LuaSettings = {}
LuaSettings.__index = LuaSettings
function LuaSettings:open(path)
    local o = setmetatable({ file = path, data = {} }, LuaSettings)
    local ok, d = pcall(dofile, path)
    if ok and type(d) == "table" then o.data = d end
    return o
end
LuaSettings.extend = function(self, o) return setmetatable(o or {}, { __index = self }) end
function LuaSettings:readSetting(k, default) local v = self.data[k] if v == nil and default ~= nil then self.data[k] = default return default end return v end
function LuaSettings:saveSetting(k, v) self.data[k] = v return self end
function LuaSettings:delSetting(k) self.data[k] = nil return self end
function LuaSettings:has(k) return self.data[k] ~= nil end
function LuaSettings:hasNot(k) return self.data[k] == nil end
function LuaSettings:isTrue(k) return self.data[k] == true end
function LuaSettings:isFalse(k) return self.data[k] == false end
function LuaSettings:nilOrTrue(k) return self.data[k] == nil or self.data[k] == true end
function LuaSettings:nilOrFalse(k) return self.data[k] == nil or self.data[k] == false end
function LuaSettings:makeTrue(k) self.data[k] = true return self end
function LuaSettings:makeFalse(k) self.data[k] = false return self end
function LuaSettings:toggle(k) self.data[k] = not self.data[k] return self end
function LuaSettings:flipNilOrTrue(k) self.data[k] = not (self.data[k] == nil or self.data[k] == true) return self end
function LuaSettings:flipNilOrFalse(k) self.data[k] = (self.data[k] == nil or self.data[k] == false) return self end
function LuaSettings:child(k) self.data[k] = self.data[k] or {} return setmetatable({ data = self.data[k], file = self.file }, LuaSettings) end
function LuaSettings:flush()
    local s = serialize(self.data)
    if not s then err("settings: unserializable data for " .. tostring(self.file)) return end
    local f = io.open(self.file, "w")
    if not f then return end
    f:write("-- ktmock\nreturn " .. s .. "\n")
    f:close()
    local ok, e = pcall(dofile, self.file)
    if not ok then err("settings file does not read back: " .. tostring(e)) end
end
function LuaSettings:close() self:flush() end
function LuaSettings:purge() os.remove(self.file) end
function LuaSettings:reset(t) self.data = t or {} end
function LuaSettings:addTableItem(k, v) self.data[k] = self.data[k] or {} table.insert(self.data[k], v) end
function LuaSettings:removeTableItem(k, i) if self.data[k] then table.remove(self.data[k], i) end end
function LuaSettings:readTableRef(k) self.data[k] = self.data[k] or {} return self.data[k] end

local lfs = {}
function lfs.attributes(path, what)
    local p = io.popen("stat -c '%F|%s|%Y' '" .. tostring(path):gsub("'", "'\\''") .. "' 2>/dev/null")
    local s = p and p:read("*l") p:close()
    if not s or s == "" then return nil end
    local kind, size, mtime = s:match("([^|]*)|(%d+)|(%d+)")
    local a = { mode = kind:find("directory") and "directory" or "file", size = tonumber(size), modification = tonumber(mtime) }
    if what then return a[what] end
    return a
end
function lfs.dir(path)
    local p = io.popen("ls -a '" .. tostring(path):gsub("'", "'\\''") .. "' 2>/dev/null")
    local names = {}
    for l in p:lines() do names[#names + 1] = l end
    p:close()
    if #names == 0 then error("cannot open " .. tostring(path)) end
    local i = 0
    return function() i = i + 1 return names[i] end, nil
end
function lfs.mkdir(p) return os.execute("mkdir -p '" .. tostring(p):gsub("'", "'\\''") .. "' 2>/dev/null") == 0 or true end
function lfs.currentdir() local p = io.popen("pwd") local s = p:read("*l") p:close() return s end
function lfs.rmdir(p) os.execute("rmdir '" .. p .. "' 2>/dev/null") return true end
function lfs.touch() return true end
function lfs.symlinkattributes(p, w) return lfs.attributes(p, w) end
setmetatable(lfs, { __index = function(_, k) addUnknown("lfs." .. k) return function() end end })

-- tiny JSON
local json = {}
local function jesc(s) return '"' .. s:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"' end
function json.encode(v)
    local t = type(v)
    if t == "nil" then return "null" elseif t == "boolean" or t == "number" then return tostring(v)
    elseif t == "string" then return jesc(v)
    elseif t == "table" then
        if #v > 0 or next(v) == nil then local p = {} for i = 1, #v do p[i] = json.encode(v[i]) end return "[" .. table.concat(p, ",") .. "]" end
        local p = {} for k, val in pairs(v) do p[#p + 1] = jesc(tostring(k)) .. ":" .. json.encode(val) end return "{" .. table.concat(p, ",") .. "}"
    end
    return "null"
end
function json.decode(s)
    local pos = 1
    local function ws() pos = s:find("[^%s]", pos) or #s + 1 end
    local val
    local function str()
        local out, i = {}, pos + 1
        while true do
            local c = s:sub(i, i)
            if c == "" then error("bad json string") end
            if c == '"' then pos = i + 1 return table.concat(out) end
            if c == "\\" then
                local n = s:sub(i + 1, i + 1)
                local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
                if n == "u" then out[#out + 1] = "?"; i = i + 6 else out[#out + 1] = map[n] or n; i = i + 2 end
            else out[#out + 1] = c; i = i + 1 end
        end
    end
    function val()
        ws()
        local c = s:sub(pos, pos)
        if c == "{" then
            pos = pos + 1; local o = {}; ws()
            if s:sub(pos, pos) == "}" then pos = pos + 1 return o end
            while true do ws(); local k = str(); ws(); pos = pos + 1; o[k] = val(); ws()
                local d = s:sub(pos, pos); pos = pos + 1; if d == "}" then return o end end
        elseif c == "[" then
            pos = pos + 1; local a = {}; ws()
            if s:sub(pos, pos) == "]" then pos = pos + 1 return a end
            while true do a[#a + 1] = val(); ws(); local d = s:sub(pos, pos); pos = pos + 1; if d == "]" then return a end end
        elseif c == '"' then return str()
        elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4 return true
        elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5 return false
        elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4 return nil
        else local n = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos); if not n or n == "" then error("bad json at " .. pos) end pos = pos + #n return tonumber(n) end
    end
    return val()
end

-- network: offline
local NET_FAIL = "network unavailable (ktmock)"
local http = { request = function() return nil, NET_FAIL end, TIMEOUT = 10 }
local socketutil = setmetatable({ set_timeout = function() end, reset_timeout = function() end,
    table_sink = function(t) return function(chunk) if chunk then t[#t + 1] = chunk end return 1 end end,
    file_sink = function() return function() return 1 end end, LARGE_BLOCK_TIMEOUT = 10, LARGE_TOTAL_TIMEOUT = 30,
    DEFAULT_BLOCK_TIMEOUT = 10, DEFAULT_TOTAL_TIMEOUT = 30, FILE_BLOCK_TIMEOUT = 10, FILE_TOTAL_TIMEOUT = 30 },
    { __index = function(_, k) addUnknown("socketutil." .. k) return function() end end })
local ltn12 = { sink = { table = function(t) return function(chunk) if chunk then t[#t + 1] = chunk end return 1 end end, file = function() return function() return 1 end end, null = function() return function() return 1 end end },
    source = { string = function() return function() return nil end end, empty = function() return function() return nil end end, file = function() return function() return nil end end },
    pump = { all = function() return nil, NET_FAIL end } }
local NetworkMgr = setmetatable({ runWhenOnline = function(_, fn) local ok, e = pcall(fn) if not ok then err("runWhenOnline: " .. tostring(e)) end end,
    runWhenConnected = function(_, fn) local ok, e = pcall(fn) if not ok then err("runWhenConnected: " .. tostring(e)) end end,
    isOnline = function() return false end, isConnected = function() return false end, isWifiOn = function() return false end,
    willRerunWhenOnline = function() return false end, willRerunWhenConnected = function() return false end, getWifiState = function() return false end },
    { __index = function(_, k) addUnknown("NetworkMgr:" .. k) return function() return false end end })

local logger = {}
for _, lv in ipairs({ "dbg", "info", "warn", "err", "crit" }) do
    logger[lv] = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        local msg = table.concat(parts, " ")
        if lv == "err" or lv == "crit" then
            -- network failures in offline mode are expected; anything else is a bug
            -- network failures in offline mode are expected, and so are messages an app raises on purpose
            -- inside a background job (ktkit's K.work shows them to the user); Lua runtime errors are bugs
            local expected = msg:find(NET_FAIL, 1, true)
                or (msg:match("work:") and not (msg:find("attempt to") or msg:find("bad argument") or msg:find("stack traceback") or msg:find("module '")))
            if expected then warnings[#warnings + 1] = msg else err("logger." .. lv .. ": " .. msg) end
        elseif lv == "warn" then warnings[#warnings + 1] = msg end
    end
end

local mods = {
    ["ui/widget/container/widgetcontainer"] = WidgetContainer, ["ui/widget/container/inputcontainer"] = InputContainer,
    ["ui/widget/container/framecontainer"] = FrameContainer, ["ui/widget/container/centercontainer"] = CenterContainer,
    ["ui/widget/container/leftcontainer"] = LeftContainer, ["ui/widget/container/rightcontainer"] = RightContainer,
    ["ui/widget/container/topcontainer"] = TopContainer, ["ui/widget/container/bottomcontainer"] = TopContainer,
    ["ui/widget/container/movablecontainer"] = WidgetContainer, ["ui/widget/container/underlinecontainer"] = WidgetContainer,
    ["ui/widget/container/alphacontainer"] = WidgetContainer, ["ui/widget/container/scrollablecontainer"] = WidgetContainer,
    ["ui/widget/verticalgroup"] = VerticalGroup, ["ui/widget/horizontalgroup"] = HorizontalGroup, ["ui/widget/overlapgroup"] = OverlapGroup,
    ["ui/widget/verticalspan"] = VerticalSpan, ["ui/widget/horizontalspan"] = HorizontalSpan, ["ui/widget/linewidget"] = LineWidget,
    ["ui/widget/textwidget"] = TextWidget, ["ui/widget/textboxwidget"] = TextBoxWidget, ["ui/widget/scrolltextwidget"] = ScrollTextWidget,
    ["ui/widget/button"] = Button, ["ui/widget/buttontable"] = ButtonTable, ["ui/widget/iconbutton"] = IconButton,
    ["ui/widget/imagewidget"] = ImageWidget, ["ui/widget/progresswidget"] = ProgressWidget, ["ui/widget/widget"] = Widget,
    ["ui/widget/infomessage"] = InfoMessage, ["ui/widget/confirmbox"] = ConfirmBox, ["ui/widget/inputdialog"] = InputDialog,
    ["ui/widget/multiinputdialog"] = MultiInputDialog, ["ui/widget/buttondialog"] = ButtonDialog, ["ui/widget/buttondialogtitle"] = ButtonDialog,
    ["ui/widget/textviewer"] = TextViewer, ["ui/widget/notification"] = Notification, ["ui/widget/imageviewer"] = ImageViewer,
    ["ui/widget/htmlboxwidget"] = (function()
        local c = class("HtmlBoxWidget", TextBoxWidget)
        function c:init() self.page_number = self.page_number or 1; self.page_count = 1 end
        function c:setContent(body) self.text = tostring(body or ""):gsub("<[^>]*>", ""); self.page_count = 1 end
        function c:getSinglePageHeight() return self.height or 100 end
        function c:getPosFromAbsPos() return 0 end
        function c:getSelectedText() return "" end
        function c:freeBb() end
        return c
    end)(), ["ui/widget/menu"] = Menu, ["ui/widget/titlebar"] = TitleBar,
    ["ui/widget/virtualkeyboard"] = WidgetContainer, ["ui/widget/inputtext"] = class("InputText"),
    ["ui/time"] = uitime, ["ui/geometry"] = Geom, ["ui/gesturerange"] = GestureRange, ["ui/uimanager"] = UIManager, ["ui/font"] = Font,
    ["ffi/blitbuffer"] = Blitbuffer, ["device"] = Device, ["luasettings"] = LuaSettings, ["libs/libkoreader-lfs"] = lfs,
    ["gettext"] = setmetatable({ ngettext = function(a, b, n) return n == 1 and a or b end, pgettext = function(_, s) return s end },
        { __call = function(_, s) return s end }),
    ["logger"] = logger, ["json"] = json, ["rapidjson"] = json, ["socket.http"] = http, ["ssl.https"] = http,
    ["socketutil"] = socketutil, ["ltn12"] = ltn12, ["ui/network/manager"] = NetworkMgr,
    ["datastorage"] = { getDataDir = function() return TMP end, getSettingsDir = function() return TMP end, getHistoryDir = function() return TMP end, getFullDataDir = function() return TMP end, getDocSettingsDir = function() return TMP end },
    ["socket"] = { gettime = function() if clock_now then return clock_now end return os.time() end, bind = function() return nil, NET_FAIL end, connect = function() return nil, NET_FAIL end, sleep = function() end, select = function() return {}, {}, "timeout" end,
        tcp = function() return setmetatable({}, { __index = function(_, k) return function() if k == "settimeout" or k == "close" or k == "setoption" then return 1 end return nil, NET_FAIL end end }) end,
        udp = function() return setmetatable({}, { __index = function(_, k) return function() if k == "settimeout" or k == "close" or k == "setoption" then return 1 end return nil, NET_FAIL end end }) end,
        dns = { toip = function() return nil, NET_FAIL end, gethostname = function() return "kobo" end } },
    ["ssl"] = { wrap = function() return nil, NET_FAIL end, newcontext = function() return nil, NET_FAIL end },
    ["mime"] = { b64 = function(s) return s end, unb64 = function(s) return s end },
    ["ui/rendertext"] = setmetatable({ sizeUtf8Text = function(_, _, _, face, t) return { x = textW(t, face), y_top = math.floor(faceSize(face) * 0.75), y_bottom = math.floor(faceSize(face) * 0.25) } end, renderUtf8Text = function(_, bb, x, y, face, text, _, _, color)
        local w = textW(text, face)
        drawTextBar(bb, x, y - math.floor(faceSize(face) * 1.1), w, math.floor(faceSize(face) * 1.4), color)
        return w
    end, getGlyph = function() return { bb = newBB(1, 1), l = 0, t = 0, ax = 10 } end },
        { __index = function(_, k) addUnknown("RenderText." .. k) return function() return 0 end end }),
    ["ui/renderimage"] = setmetatable({ renderImageFile = function() return nil end, renderImageData = function() return nil end, scaleBlitBuffer = function(_, bb) return bb end },
        { __index = function(_, k) addUnknown("RenderImage." .. k) return function() return nil end end }),
    ["ui/event"] = { new = function(_, name, ...) return { handler = "on" .. tostring(name), args = { ... } } end },
    ["ui/size"] = setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return 10 end }) end }),
    ["util"] = setmetatable({ splitToChars = function(s) local t = {} for c in tostring(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do t[#t + 1] = c end return t end,
        tableDeepCopy = function(t) local function cp(x) if type(x) ~= "table" then return x end local o = {} for k, v in pairs(x) do o[k] = cp(v) end return o end return cp(t) end,
        htmlEntitiesToUtf8 = function(s) return s end, trim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end,
        urlEncode = function(s) return s end, fileExists = function(p) local f = io.open(p) if f then f:close() return true end return false end,
        getFileNameSuffix = function(p) return p:match("%.([^.]+)$") end,
        unicodeCodepointToUtf8 = function(c)
            if c < 0x80 then return string.char(c) elseif c < 0x800 then return string.char(0xC0 + math.floor(c / 64), 0x80 + c % 64)
            elseif c < 0x10000 then return string.char(0xE0 + math.floor(c / 4096), 0x80 + math.floor(c / 64) % 64, 0x80 + c % 64)
            else return string.char(0xF0 + math.floor(c / 262144), 0x80 + math.floor(c / 4096) % 64, 0x80 + math.floor(c / 64) % 64, 0x80 + c % 64) end
        end,
        lastIndexOf = function(s, c) local i = s:match(".*()" .. c:gsub("%p", "%%%0")) return i or -1 end, splitFilePathName = function(p) return p:match("^(.-)([^/]*)$") end },
        { __index = function(_, k) addUnknown("util." .. k) return function(...) return ... end end }),
    ["ffi/util"] = setmetatable({ template = function(s, ...) local a = { ... } return (tostring(s):gsub("%%(%d)", function(i) return tostring(a[tonumber(i)]) end)) end,
        getTimestamp = function() if clock_now then return clock_now end local s, us = os.time(), 0; local ok, socket = pcall(require, "socket"); if ok and socket and socket.gettime then return socket.gettime() end return s + us end,
        gettime = function() return os.time(), 0 end, sleep = function() end, usleep = function() end, realpath = function(p) return p end, joinPath = function(a, b) return a .. "/" .. b end },
        { __index = function(_, k) addUnknown("ffiUtil." .. k) return function() end end }),
    ["version"] = { getCurrentRevision = function() return "v2026.07-ktmock" end, getNormalizedCurrentVersion = function() return 202607 end },
}
local real_require = require
_G.require = function(name)
    if package.loaded[name] ~= nil then return package.loaded[name] end
    local m = mods[name]
    if m ~= nil then package.loaded[name] = m return m end
    local ok, r = pcall(real_require, name)
    if ok then return r end
    -- a KOReader module this mock doesn't know: permissive stand-in
    if name:match("^ui/") or name:match("^ffi/") or name:match("^apps/") or name:match("^frontend") or name:match("^document") then
        addUnknown("module " .. name)
        local p = Perm(name)
        package.loaded[name] = p
        return p
    end
    error(r, 2)
end

-- ------------------------------------------------------------------ load the apps' search path and kt_common stand-in
local apps_dir = ROOT .. "/apps"
local p = io.popen("ls -d '" .. apps_dir .. "'/*.koplugin")
for d in p:lines() do package.path = d .. "/?.lua;" .. package.path end
p:close()
package.loaded["kt_common"] = { dataDir = function(app) local d = TMP .. "/" .. app os.execute("mkdir -p '" .. d .. "'") return d end }
os.getenv = (function(orig) return function(k) if k == "KT_APP" then return APP end return orig(k) end end)(os.getenv)

-- KT_MOCK_PLUGIN=<dir.koplugin>: load the app from there instead of apps/ (the mock's own self-test)
local plugin = os.getenv("KT_MOCK_PLUGIN") or (apps_dir .. "/kt_" .. APP .. ".koplugin")
if os.getenv("KT_MOCK_PLUGIN") then package.path = plugin .. "/?.lua;" .. package.path end
local ok, e = pcall(dofile, plugin .. "/main.lua")
if not ok then err("main.lua: " .. tostring(e)) end
local kitok, kite = pcall(dofile, apps_dir .. "/kt_kit.koplugin/main.lua") -- themes title bars, like on the Kobo
if not kitok then warnings[#warnings + 1] = "kt_kit main.lua: " .. tostring(kite) end
local entry = rawget(_G, "KT_APPS") and _G.KT_APPS[APP]
local closed = false
if not entry then err("app '" .. APP .. "' did not register in KT_APPS")
else
    local ok2, e2 = xpcall(function() entry(function() closed = true end) end, debug.traceback)
    if not ok2 then err("open: " .. tostring(e2)) end
end

-- ------------------------------------------------------------------ drive it
local frame = newBB(W, H)

local function paint()
    tappables = {}
    frame:paintRect(0, 0, W, H, Color8(255))
    for _, w in ipairs(shown) do
        if type(w) == "table" and w.paintTo then
            local n0 = #tappables
            local okp, ep = xpcall(function() w:paintTo(frame, 0, 0) end, debug.traceback)
            if not okp then err("paint: " .. tostring(ep)) end
            for k = n0 + 1, #tappables do tappables[k].win = w end
        end
    end
end

-- Which shown widgets get input: like KOReader's UIManager, the topmost one that is not a toast, and
-- below it only widgets marked is_always_active. (Taps never reach what is under a dialog.)
local function inputWindows()
    local out = {}
    for i = #shown, 1, -1 do
        local w = shown[i]
        if type(w) == "table" and not w.toast then
            out[w] = true
            for j = i - 1, 1, -1 do if type(shown[j]) == "table" and shown[j].is_always_active then out[shown[j]] = true end end
            break
        end
    end
    return out
end
local function windowOf(target)
    local seen = {}
    local function has(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 40 then return false end
        if w == target then return true end
        seen[w] = true
        for _, c in ipairs(w) do if has(c, depth + 1) then return true end end
        for _, k in ipairs({ "board", "frame", "vg", "layout", "container", "inner" }) do if has(rawget(w, k), depth + 1) then return true end end
        return false
    end
    for i = #shown, 1, -1 do if has(shown[i], 0) then return shown[i] end end
end

-- gesture-handling widgets (boards): collect after paint, with their dimen (win = only that window's)
local function boards(win)
    local out = {}
    local seen = {}
    local function walk(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 40 then return end
        seen[w] = true
        if rawget(w, "ges_events") and w.dimen and (w.dimen.w or 0) > 0 then out[#out + 1] = w end
        for _, c in ipairs(w) do walk(c, depth + 1) end
        for _, k in ipairs({ "board", "frame", "vg", "layout", "container", "inner" }) do
            local c = rawget(w, k)
            if type(c) == "table" then walk(c, depth + 1) end
        end
    end
    if win then walk(win, 0) else for _, s in ipairs(shown) do walk(s, 0) end end
    return out
end
-- does widget b have a handler for gesture kind?
local function handles(b, kind)
    if type(b.ges_events) ~= "table" then return false end
    for ev, spec in pairs(b.ges_events) do
        if type(spec) == "table" then
            for _, g in ipairs(spec) do
                if type(g) == "table" and g.ges == kind and type(b["on" .. (spec.event or ev)]) == "function" then return true end
            end
        end
    end
    return false
end

-- KT_MOCK_GESTURES=1: swipes go in all 8 directions (picked from the tap point, so the tap
-- sequence is unchanged) and boards also get pan / hold-pan drags with their releases.
local GESTURES = os.getenv("KT_MOCK_GESTURES")
local DIRS8 = { "west", "east", "north", "south", "northwest", "northeast", "southwest", "southeast" }
local function makeGes(kind, x, y, dx, dy)
    local dir = GESTURES and DIRS8[(x + y) % 8 + 1] or "west"
    dx, dy = dx or 0, dy or 0
    local ge = { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, direction = dir, distance = 200, time = uitime.monotonic() }
    if GESTURES then
        ge.start_pos = Geom:new{ x = x - dx, y = y - dy, w = 0, h = 0 }
        ge.end_pos = Geom:new{ x = x, y = y, w = 0, h = 0 }
        ge.relative = { x = dx, y = dy }
    end
    return ge
end
-- one widget's ges_events, like KOReader's InputContainer:onGesture: every range that matches the
-- gesture (kind, point, direction) calls on<Event>(self, args, ges); a handler returning true stops it.
-- Returns called (some handler ran), consumed.
local function widgetGesture(b, ge)
    local called = false
    if type(b.ges_events) ~= "table" then return false, false end
    for ev, spec in pairs(b.ges_events) do
        if type(spec) == "table" then
            for _, g in ipairs(spec) do
                if type(g) == "table" and g.ges == ge.ges then
                    local okm, m, why = pcall(g.match, g, ge)
                    if okm and why == "range" then err(ge.ges .. " " .. ev .. ": its gesture range function returned nothing (KOReader would crash here)") end
                    if not okm then m = true end -- a GestureRange the app built itself
                    local h = m and b["on" .. (spec.event or ev)]
                    if type(h) == "function" then
                        called = true
                        local okg, res = xpcall(function() return h(b, spec.args, ge) end, debug.traceback)
                        if not okg then err(ge.ges .. " " .. ev .. ": " .. tostring(res)) return true, true end
                        if res then return true, true end
                        break -- next event name
                    end
                end
            end
        end
    end
    return called, false
end
local function fireGesture(b, kind, x, y, dx, dy)
    return (widgetGesture(b, makeGes(kind, x, y, dx, dy)))
end
-- a gesture at a point, delivered the way KOReader does it: through a window's widget tree, children
-- (the array part) before their parent, until a handler consumes it. Taps and holds on a button press it.
local function deliver(win, kind, x, y, dx, dy)
    local ge = makeGes(kind, x, y, dx, dy)
    if kind == "tap" or kind == "hold" then
        for k = #tappables, 1, -1 do
            local t = tappables[k]
            if t.win == win and x >= t.x and y >= t.y and x < t.x + t.w and y < t.y + t.h and (kind == "tap" or t.hold) then
                local okt, et = xpcall(kind == "tap" and t.fn or t.hold, debug.traceback)
                if not okt then err(kind .. " " .. tostring(t.label) .. ": " .. tostring(et)) end
                return true
            end
        end
    end
    local seen, called = {}, false
    local function walk(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 60 or rawget(w, "__name") then return false end
        seen[w] = true
        for _, c in ipairs(w) do if walk(c, depth + 1) then return true end end
        local c1, consumed = widgetGesture(w, ge)
        called = called or c1
        return consumed
    end
    walk(win, 0)
    return called
end
local noop_gestures = 0
local function runTimers(rounds)
    for _ = 1, rounds do
        if #scheduled == 0 then return true end
        table.sort(scheduled, function(a, b) if a.due ~= b.due then return a.due < b.due end return a.seq < b.seq end)
        local batch, rest = scheduled, {}
        if clock_now then
            if scheduled[1].due > clock_now then clock_now = scheduled[1].due end
            batch = {}
            for _, t in ipairs(scheduled) do if t.due <= clock_now then batch[#batch + 1] = t else rest[#rest + 1] = t end end
        else
            timer_vt = math.max(timer_vt, scheduled[#scheduled].due)
        end
        scheduled = rest
        running_batch = batch
        for _, t in ipairs(batch) do
            if not t.cancelled then
                local okt, et = xpcall(t.fn, debug.traceback)
                if not okt then err("timer: " .. tostring(et)) end
            end
        end
        running_batch = {}
        if #scheduled > TIMER_CAP then
            note(string.format("more than %d timers pending (a timer that schedules several more each time?): kept the newest %d", TIMER_CAP, TIMER_CAP))
            table.sort(scheduled, function(a, b) return a.seq < b.seq end)
            local keep = {}
            for k = #scheduled - TIMER_CAP + 1, #scheduled do keep[#keep + 1] = scheduled[k] end
            scheduled = keep
        end
    end
    return #scheduled == 0
end
-- with the mock clock: let secs pass, running each timer at its due time (at most cap rounds)
local function advanceClock(secs, cap)
    local stop = clock_now + secs
    for _ = 1, cap or 100 do
        table.sort(scheduled, function(a, b) if a.due ~= b.due then return a.due < b.due end return a.seq < b.seq end)
        if not scheduled[1] or scheduled[1].due > stop then clock_now = math.max(clock_now, stop) return true end
        runTimers(1)
    end
    note(string.format("timers still due after %d rounds in %g s of mock time: moved the clock on, they run later", cap or 100, secs))
    clock_now = math.max(clock_now, stop)
    return false
end
-- after each tap or press: two rounds of timers, or with the mock clock KT_MOCK_CLOCK seconds of time
local function passTime()
    if clock_now then advanceClock(CLOCK_STEP) else runTimers(2) end
end
-- run timers until none is left, at most cap rounds (a repeating timer never ends: reports the cap)
local function settle(cap)
    cap = cap or 50
    for r = 1, cap do if runTimers(1) then return true, r end end
    return false, cap
end

paint()
runTimers(3)
paint()
-- Scripted UI test: KT_MOCK_SCRIPT=<file.lua> runs that file instead of random taps. It gets a table `ui`:
--   paint(), labels(), shown, check(cond, msg)
--   press(pattern): a button / menu item / dialog button whose label matches (Lua pattern), on the
--     widget that has input (the top one); one only under a dialog is still pressed, with a note
--   tapBoard(fx, fy[, kind]): a tap (or hold, ...) at a fraction of the board: the biggest widget on the
--     top screen with a handler for that gesture (one marked kt_board = true wins); a tap that reaches
--     no handler is an error
--   tap(x, y[, kind]): a gesture at a screen point, delivered like KOReader does (buttons, then the
--     widget tree, children first); returns whether anything handled it
--   timers(n): n rounds of timers (pending ones are kept between calls)
--   settle(cap): timers until none is left (at most cap rounds, default 50); returns done, rounds
--   advance(secs): with KT_MOCK_CLOCK, move the clock on and run the timers due by then
--   now(): the mock clock (nil without KT_MOCK_CLOCK); notes: the mock's warnings so far
if os.getenv("KT_MOCK_SCRIPT") then
    local ui = { shown = shown, notes = notes }
    function ui.paint() paint() end
    function ui.labels() paint() local t = {} for _, x in ipairs(tappables) do t[#t + 1] = x.label end return t end
    function ui.press(pat)
        paint()
        local inw, found, below = inputWindows(), nil, nil
        for k = #tappables, 1, -1 do
            local t = tappables[k]
            if t.label and t.label:find(pat) then
                if inw[t.win] then found = t break end
                below = below or t
            end
        end
        local t = found or below
        if t then
            if not found then note("press '" .. pat .. "' found its button only under a dialog: pressed it anyway, though in KOReader that tap would reach the dialog") end
            local okp, ep = xpcall(t.fn, debug.traceback)
            if not okp then err("press " .. t.label .. ": " .. tostring(ep)) end
            passTime()
            return true
        end
        err("no button matching '" .. pat .. "' (have: " .. table.concat(ui.labels(), " | ") .. ")")
        return false
    end
    function ui.tapBoard(fx, fy, kind)
        kind = kind or "tap"
        paint()
        local inw = inputWindows()
        local b, marked, under
        for _, x in ipairs(boards()) do
            if handles(x, kind) then
                if inw[windowOf(x)] then
                    if x.kt_board then if not marked or x.dimen.w * x.dimen.h > marked.dimen.w * marked.dimen.h then marked = x end end
                    if not b or x.dimen.w * x.dimen.h > b.dimen.w * b.dimen.h then b = x end
                elseif not under or x.dimen.w * x.dimen.h > under.dimen.w * under.dimen.h then under = x end
            end
        end
        b = marked or b
        if not b and under then
            b = under
            local top = shown[#shown]
            note("tapBoard reached a board under a dialog (" .. tostring(top and top.__name) .. " '" .. tostring(top and (top.text or top.title) or ""):sub(1, 40):gsub("\n", " ") .. "'): tapped it anyway, though in KOReader that tap would reach the dialog")
        end
        if not b then err("tapBoard: no board widget handles a '" .. kind .. "' gesture") return false end
        local d = b.dimen
        local x, y = d.x + math.floor(d.w * fx), d.y + math.floor(d.h * fy)
        local called = fireGesture(b, kind, x, y)
        if not called then err(string.format("tapBoard(%.3g, %.3g): the %s at %d,%d is outside the board's gesture range", fx, fy, kind, x, y)) end
        passTime()
        return called
    end
    function ui.tap(x, y, kind)
        paint()
        local called = false
        for w in pairs(inputWindows()) do called = deliver(w, kind or "tap", x, y) or called end
        passTime()
        return called
    end
    function ui.timers(n) return runTimers(n or 1) end
    function ui.settle(cap)
        local done, r = settle(cap)
        if not done then note("ui.settle: timers still pending after " .. r .. " rounds (a repeating timer?)") end
        return done, r
    end
    function ui.advance(secs, cap)
        if not clock_now then err("ui.advance needs KT_MOCK_CLOCK") return false end
        return advanceClock(secs, cap or 10000)
    end
    function ui.now() return clock_now end
    function ui.check(c, msg) if not c then err("check: " .. msg) end end
    -- the newest error must match pat (a test of the mock that expects one): it is taken off the list
    function ui.expectError(pat, msg)
        local last = errors[#errors]
        if last and last:find(pat) then table.remove(errors) return true end
        err("check: expected an error matching '" .. pat .. "'" .. (msg and (" (" .. msg .. ")") or "") .. ", got " .. tostring(last))
        return false
    end
    local fn, e = loadfile(os.getenv("KT_MOCK_SCRIPT"))
    if not fn then err("script: " .. tostring(e)) else
        local oks, es = xpcall(function() fn(ui) end, debug.traceback)
        if not oks then err("script: " .. tostring(es)) end
    end
    TAPS = 0
end
local rnd = tonumber(os.getenv("KT_MOCK_SEED") or "") or 12345 -- KT_MOCK_SEED: another sequence of random taps
local function rand(n) rnd = (rnd * 1103515245 + 12345) % 2147483648 return rnd % n end
local tapped, dialogs = 0, 0
for i = 1, TAPS do
    if closed or #shown == 0 then break end
    paint()
    local top = shown[#shown]
    -- close dialogs that pile up (like a user tapping their OK / outside)
    if #shown > 1 and i % 3 == 0 then
        dialogs = dialogs + 1
        UIManager:close(top)
    else
        -- only the widget that has input (the top one) can be tapped, as in KOReader
        local inw = inputWindows()
        local avail, bs = {}, {}
        for _, t in ipairs(tappables) do if inw[t.win] then avail[#avail + 1] = t end end
        for w in pairs(inw) do for _, b in ipairs(boards(w)) do bs[#bs + 1] = b end end
        local pick = rand(3)
        if pick < 2 and #avail > 0 then
            local t = avail[rand(#avail) + 1]
            -- don't press the app's own Exit before the other buttons had a go
            if not (t.label and t.label:match("[Ee]xit") and i < TAPS - 2) then
                if os.getenv("KT_MOCK_TRACE") then io.stderr:write("tap ", i, " ", tostring(t.label), "\n") end
                local okt, et = xpcall(t.fn, debug.traceback)
                if not okt then err("tap " .. tostring(t.label) .. ": " .. tostring(et)) end
                tapped = tapped + 1
            end
        elseif #bs > 0 then
            local b = bs[rand(#bs) + 1]
            local win = windowOf(b) or top
            local d = b.dimen
            local x, y = d.x + rand(math.max(1, d.w)), d.y + rand(math.max(1, d.h))
            -- keep away from the header's Exit box (top right) until the last taps
            if y < 140 and x > W - 160 and i < TAPS - 2 then x = W - 400 end
            if os.getenv("KT_MOCK_TRACE") then io.stderr:write("board ", i, " ", x, ",", y, "\n") end
            -- delivered at that point through the screen's widgets (a full-screen swipe catcher no longer
            -- swallows taps meant for the board inside it)
            local kind = rand(4) == 0 and "hold" or "tap"
            if not deliver(win, kind, x, y) and not deliver(win, "touch", x, y) then noop_gestures = noop_gestures + 1 end
            if rand(5) == 0 then deliver(win, "swipe", x, y) end
            if GESTURES and rand(4) == 0 then -- a drag across the board, then its release
                local hold = rand(2) == 0
                local x2, y2 = d.x + rand(math.max(1, d.w)), d.y + rand(math.max(1, d.h))
                for s = 1, 3 do
                    local px, py = x + math.floor((x2 - x) * s / 3), y + math.floor((y2 - y) * s / 3)
                    deliver(win, hold and "hold_pan" or "pan", px, py, px - x, py - y)
                end
                if not deliver(win, hold and "hold_pan_release" or "pan_release", x2, y2, x2 - x, y2 - y) and hold then
                    deliver(win, "hold_release", x2, y2)
                end
            end
            tapped = tapped + 1
        end
    end
    passTime()
end
-- the picture: the app as left, without dialogs still open on top
while #shown > 1 do UIManager:close(shown[#shown]) end
paint()
if OUT then frame:writePPM(OUT) end

-- ------------------------------------------------------------------ report
local unk = {}
for k, n in pairs(unknown) do unk[#unk + 1] = k .. " x" .. n end
table.sort(unk)
print(string.format("%s: %d errors, %d taps, %d dialogs closed, %d widgets shown%s", APP, #errors, tapped, dialogs, #shown, closed and ", closed" or ""))
for i, e in ipairs(errors) do if i <= 8 then print("  ERROR " .. e:gsub("\n", "\n        ")) end end
if noop_gestures > 0 and os.getenv("KT_MOCK_VERBOSE") then note(noop_gestures .. " board gestures reached no handler") end
for i, n in ipairs(notes) do if i <= 8 then print("  NOTE " .. n) end end
if os.getenv("KT_MOCK_VERBOSE") then
    for _, w in ipairs(warnings) do print("  warn " .. w) end
    if #unk > 0 then print("  mock gaps: " .. table.concat(unk, ", ")) end
end
os.exit(#errors == 0 and 0 or 1)
