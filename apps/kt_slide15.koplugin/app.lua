-- ===== kobotools mini game kit (shared, inlined per plugin) =====
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = { BLACK = Blitbuffer.COLOR_BLACK, WHITE = Blitbuffer.COLOR_WHITE,
            G1 = Blitbuffer.COLOR_GRAY_2, G2 = Blitbuffer.COLOR_GRAY_5, G3 = Blitbuffer.COLOR_GRAY_E }
local _scale
function K.face(px)
    _scale = _scale or (Screen:scaleBySize(1000) / 1000)
    return Font:getFace("cfont", math.max(6, px / _scale))
end

-- draw text centred on (cx,cy) (align "l": cx is left edge, "r": right edge). Returns width.
function K.text(bb, str, cx, cy, px, o)
    o = o or {}
    str = tostring(str)
    local face = K.face(px)
    local cap = RenderText:sizeUtf8Text(0, nil, face, "H", true, o.bold).y_top
    local w = RenderText:sizeUtf8Text(0, nil, face, str, true, o.bold).x
    local x = cx - w / 2
    if o.align == "l" then x = cx elseif o.align == "r" then x = cx - w end
    RenderText:renderUtf8Text(bb, math.floor(x + 0.5), math.floor(cy + cap / 2 + 0.5), face, str, true, o.bold, o.color or K.BLACK)
    return w
end

function K.textWidth(str, px, bold)
    return RenderText:sizeUtf8Text(0, nil, K.face(px), tostring(str), true, bold).x
end

function K.line(bb, x1, y1, x2, y2, t, c)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local h = t / 2
    for i = 0, n do
        bb:paintRect(math.floor(x1 + dx * i / n - h + 0.5), math.floor(y1 + dy * i / n - h + 0.5), t, t, c or K.BLACK)
    end
end

function K.triangle(bb, cx, cy, r, c)  -- filled, pointing up
    local top, bot = cy - r, cy + r * 0.8
    local hh = bot - top
    for y = 0, math.floor(hh) do
        local half = (r * 1.05) * (y / hh)
        bb:paintRect(math.floor(cx - half), math.floor(top + y), math.max(1, math.floor(half * 2)), 1, c or K.BLACK)
    end
end

function K.diamond(bb, cx, cy, r, c)
    for y = -r, r do
        local half = r - math.abs(y)
        bb:paintRect(cx - half, cy + y, half * 2 + 1, 1, c or K.BLACK)
    end
end

-- framed box
function K.box(bb, x, y, w, h, bw, c)
    bb:paintRect(x, y, w, bw, c or K.BLACK); bb:paintRect(x, y + h - bw, w, bw, c or K.BLACK)
    bb:paintRect(x, y, bw, h, c or K.BLACK); bb:paintRect(x + w - bw, y, bw, h, c or K.BLACK)
end

-- Base full-screen game widget. Subclass with :extend{ name=..., drawGame=function(self, bb) end }
local Game = InputContainer:extend{ covers_fullscreen = true }
function Game:init()
    self.W, self.H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.W, h = self.H }
    self.ges_events = { KtTap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.hits = {}
    if self.onInit then self:onInit() end
end
function Game:onKtTap(_, ges)
    if not ges or not ges.pos then return true end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if ges.pos.x >= h.x and ges.pos.x < h.x + h.w and ges.pos.y >= h.y and ges.pos.y < h.y + h.h then
            h.fn(ges.pos.x - h.x, ges.pos.y - h.y)
            return true
        end
    end
    return true
end
function Game:hit(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end
function Game:paintTo(bb, x, y)
    bb:paintRect(0, 0, self.W, self.H, K.WHITE)
    self.hits = {}
    self:drawGame(bb)
end
function Game:refresh(mode) UIManager:setDirty(self, mode or "ui") end
function Game:button(bb, x, y, w, h, label, fn, o)
    o = o or {}
    local KK = package.loaded["ktkit"]
    if o.selected then
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(128, 48, 192, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(238, 224, 255, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(128, 48, 192, 0xFF))
        K.text(bb, title, self.W / 2, 64, 60, { bold = true, color = K.WHITE })
    else
        K.text(bb, title, self.W / 2, 70, 60, { bold = true })
        bb:paintRect(40, 118, self.W - 80, 4, K.BLACK)
    end
    K.text(bb, status or "", self.W / 2, 175, 42, { bold = false })
    return 215
end
-- bottom bar of buttons: list of {label, fn, selected}. Returns top y of bar.
function Game:bottomBar(bb, items, h)
    h = h or 110
    local n = #items
    local gap = 20
    local w = math.floor((self.W - 80 - gap * (n - 1)) / n)
    local y = self.H - h - 40
    for i, it in ipairs(items) do
        self:button(bb, 40 + (i - 1) * (w + gap), y, w, h, it[1], it[2], { selected = it[3] })
    end
    return y
end
function Game:close()
    UIManager:close(self)
    if self.on_close then self.on_close() end
end

local function ktSettings(app)
    local KT = package.loaded["kt_common"]
    local dir = KT and KT.dataDir(app) or "/tmp"
    return require("luasettings"):open(dir .. "/state.lua")
end
-- ===== end kit =====
-- ===== Slide puzzle =====
local SZ = Game:extend{ name = "kt_slide15_screen" }

function SZ:onInit()
    self.set = ktSettings("slide15")
    self.n = self.set:readSetting("n") or 4
    self.best = self.set:readSetting("best") or {}
    local t = self.set:readSetting("tiles")
    if type(t) == "table" and #t == self.n * self.n then
        self.t = t
        self.moves = self.set:readSetting("moves") or 0
    else
        self:shuffle()
    end
end

function SZ:save()
    self.set:saveSetting("n", self.n); self.set:saveSetting("best", self.best)
    self.set:saveSetting("tiles", self.t); self.set:saveSetting("moves", self.moves)
    self.set:flush()
end

-- ENGINE START (methods on SZ; tests supply their own SZ table)
function SZ:solved()
    local n2 = self.n * self.n
    for i = 1, n2 - 1 do if self.t[i] ~= i then return false end end
    return self.t[n2] == 0
end

-- Always solvable: scramble by performing random legal slides from the solved position.
function SZ:shuffle()
    local n = self.n
    local n2 = n * n
    local t = {}
    for i = 1, n2 - 1 do t[i] = i end
    t[n2] = 0
    local blank, prev = n2, nil
    local steps = 60 * n2
    for _ = 1, steps do
        local bx, by = (blank - 1) % n, math.floor((blank - 1) / n)
        local opts = {}
        if bx > 0 then opts[#opts + 1] = blank - 1 end
        if bx < n - 1 then opts[#opts + 1] = blank + 1 end
        if by > 0 then opts[#opts + 1] = blank - n end
        if by < n - 1 then opts[#opts + 1] = blank + n end
        local pick
        repeat pick = opts[math.random(#opts)] until pick ~= prev or #opts == 1
        t[blank] = t[pick]; t[pick] = 0
        prev, blank = blank, pick
    end
    self.t = t
    self.moves = 0
    self.hist = {}
    if self:solved() then self:shuffle() return end
    self:save()
end

function SZ:tapCell(cx, cy)   -- 0-based col,row
    if self:solved() then return end
    local n = self.n
    local idx = cy * n + cx + 1
    local blank
    for i = 1, n * n do if self.t[i] == 0 then blank = i break end end
    local bx, by = (blank - 1) % n, math.floor((blank - 1) / n)
    if cx ~= bx and cy ~= by then return end
    if cx == bx and cy == by then return end
    local before = {}
    for i = 1, n * n do before[i] = self.t[i] end
    -- slide the chain between tapped tile and blank
    local dx = (cx == bx) and 0 or ((bx > cx) and 1 or -1)
    local dy = (cy == by) and 0 or ((by > cy) and 1 or -1)
    local x, y = bx, by
    while x ~= cx or y ~= cy do
        local px, py = x - dx, y - dy
        self.t[y * n + x + 1] = self.t[py * n + px + 1]
        x, y = px, py
    end
    self.t[cy * n + cx + 1] = 0
    self.moves = self.moves + 1
    self.hist = self.hist or {}
    self.hist[#self.hist + 1] = { t = before, moves = self.moves - 1 }
    if #self.hist > 300 then table.remove(self.hist, 1) end
    local won = self:solved()
    if won then
        local b = self.best[tostring(n)]
        if not b or self.moves < b then self.best[tostring(n)] = self.moves; self.newbest = true else self.newbest = false end
    end
    self:save()
    self:refresh((won or self.moves % 10 == 0) and "full" or "ui")
end

-- ENGINE END

function SZ:drawGame(bb)
    local n = self.n
    local best = self.best[tostring(n)]
    local status
    if self:solved() then
        status = "Solved in " .. self.moves .. " moves!" .. (self.newbest and "  New best!" or "")
    else
        status = "Moves: " .. self.moves .. "     Best (" .. n .. "x" .. n .. "): " .. (best or "-")
    end
    self:header(bb, "Slide Puzzle", status)
    -- size selector
    local sy = 215
    local bw, gap = 200, 20
    local x0 = math.floor((self.W - (3 * bw + 2 * gap)) / 2)
    for i, s in ipairs({ 3, 4, 5 }) do
        self:button(bb, x0 + (i - 1) * (bw + gap), sy, bw, 90, s .. " x " .. s, function()
            self.n = s; self:shuffle(); self.newbest = false; self:refresh("full")
        end, { selected = (s == n) })
    end
    -- board
    local total = 900
    local cell = math.floor(total / n)
    total = cell * n
    local bx = math.floor((self.W - total) / 2)
    local by = 335
    bb:paintRect(bx - 8, by - 8, total + 16, total + 16, K.BLACK)
    bb:paintRect(bx, by, total, total, K.WHITE)
    local fs = (n == 3) and 130 or ((n == 4) and 100 or 76)
    for i = 1, n * n do
        local v = self.t[i]
        local cx, cy = (i - 1) % n, math.floor((i - 1) / n)
        local x, y = bx + cx * cell, by + cy * cell
        if v ~= 0 then
            local ok = (v == i)
            local KK = package.loaded["ktkit"]
            if KK then KK.fill(bb, x + 4, y + 4, cell - 8, cell - 8, ok and KK.C.lgreen or KK.C.lyellow)
            else bb:paintRect(x + 4, y + 4, cell - 8, cell - 8, ok and K.G3 or K.WHITE) end
            bb:paintBorder(x + 4, y + 4, cell - 8, cell - 8, 5, K.BLACK, 14, true)
            K.text(bb, tostring(v), x + cell / 2, y + cell / 2, fs, { bold = true })
        else
            bb:paintRect(x + 4, y + 4, cell - 8, cell - 8, K.G3)
        end
    end
    self:hit(bx, by, total, total, function(px, py)
        self:tapCell(math.floor(px / cell), math.floor(py / cell))
    end)
    self:bottomBar(bb, {
        { "New Game", function() self:shuffle(); self.newbest = false; self:refresh("full") end },
        { "Undo", function()
            local h = self.hist and table.remove(self.hist)
            if not h or self:solved() then return end
            self.t, self.moves = h.t, h.moves
            self:save(); self:refresh("ui")
        end },
        { "Exit", function() self:close() end },
    }, 110)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    UIManager:show(SZ:new{ on_close = on_close })
end
return __kt_app
