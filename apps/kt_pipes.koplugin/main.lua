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
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(32, 80, 208, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(221, 230, 255, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(32, 80, 208, 0xFF))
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

-- ===== Pipes =====
-- connection bits: 1=up 2=right 4=down 8=left
local DR = { { 1, 0, -1, 4 }, { 2, 1, 0, 8 }, { 4, 0, 1, 1 }, { 8, -1, 0, 2 } } -- bit, dc, dr, opposite

local Pipes = Game:extend{ name = "kt_pipes_screen" }

local function rot(m) return ((m * 2) % 16) + math.floor(m / 8) end

function Pipes:build(n)
    self.n = n
    local N = n * n
    local t = {}
    for i = 1, N do t[i] = 0 end
    -- random spanning tree (randomised Prim)
    local inTree, frontier = {}, {}
    local function add(c, r)
        inTree[(r - 1) * n + c] = true
        for _, d in ipairs(DR) do
            local nc, nr = c + d[2], r + d[3]
            if nc >= 1 and nc <= n and nr >= 1 and nr <= n and not inTree[(nr - 1) * n + nc] then
                frontier[#frontier + 1] = { c, r, nc, nr, d[1], d[4] }
            end
        end
    end
    add(math.random(n), math.random(n))
    while #frontier > 0 do
        local k = math.random(#frontier)
        local f = frontier[k]
        frontier[k] = frontier[#frontier]; frontier[#frontier] = nil
        local ni = (f[4] - 1) * n + f[3]
        if not inTree[ni] then
            local ci = (f[2] - 1) * n + f[1]
            t[ci] = t[ci] + f[5]
            t[ni] = t[ni] + f[6]
            add(f[3], f[4])
        end
    end
    self.sol = t
    -- source tile: any cell with >= 1 connection, prefer near centre
    local sc, sr = math.floor((n + 1) / 2), math.floor((n + 1) / 2)
    self.src = (sr - 1) * n + sc
    -- scramble
    local g
    repeat
        g = {}
        for i = 1, N do
            local m = t[i]
            for _ = 1, math.random(0, 3) do m = rot(m) end
            g[i] = m
        end
        self.g = g
        local c = self:connected()
        local cnt = 0
        for _ in pairs(c) do cnt = cnt + 1 end
        self.solved = (cnt == N)
    until not self.solved
    self.moves = 0
    self.solved = false
end

function Pipes:connected()
    local n, g = self.n, self.g
    local seen = { [self.src] = true }
    local stack = { self.src }
    while #stack > 0 do
        local i = table.remove(stack)
        local c, r = (i - 1) % n + 1, math.floor((i - 1) / n) + 1
        for _, d in ipairs(DR) do
            if g[i] % (d[1] * 2) >= d[1] then
                local nc, nr = c + d[2], r + d[3]
                if nc >= 1 and nc <= n and nr >= 1 and nr <= n then
                    local ni = (nr - 1) * n + nc
                    if not seen[ni] and g[ni] % (d[4] * 2) >= d[4] then
                        seen[ni] = true; stack[#stack + 1] = ni
                    end
                end
            end
        end
    end
    return seen
end

function Pipes:onInit()
    self.set = ktSettings("pipes")
    self.best = self.set:readSetting("best") or {}
    self:build(self.set:readSetting("size") == 8 and 8 or 6)
    -- resume the puzzle in progress
    local g = self.set:readSetting("game")
    if type(g) == "table" and (g.n == 6 or g.n == 8) and type(g.g) == "table" and #g.g == g.n * g.n and type(g.sol) == "table" then
        self.n, self.g, self.sol, self.src, self.moves, self.solved = g.n, g.g, g.sol, g.src or self.src, g.moves or 0, false
    end
end

function Pipes:keep()
    if self.solved then self.set:delSetting("game")
    else self.set:saveSetting("game", { n = self.n, g = self.g, sol = self.sol, src = self.src, moves = self.moves }) end
    self.set:flush()
end

function Pipes:newGame(n)
    n = n or self.n
    self:build(n)
    self.set:saveSetting("size", n)
    self:keep()
end

function Pipes:tapCell(i)
    if self.solved then return end
    self.g[i] = rot(self.g[i])
    self.moves = self.moves + 1
    local c, cnt = self:connected(), 0
    for _ in pairs(c) do cnt = cnt + 1 end
    self.solved = cnt == self.n * self.n
    self:keep()
    if cnt == self.n * self.n then
        self.solved = true
        local b = self.best[tostring(self.n)]
        if not b or self.moves < b then
            self.best[tostring(self.n)] = self.moves
            self.newBest = true
            self.set:saveSetting("best", self.best)
            self.set:flush()
        end
        self:refresh("full")
    else
        self:refresh(self.moves % 10 == 0 and "full" or "ui")
    end
end

function Pipes:drawGame(bb)
    local n = self.n
    local conn = self:connected()
    local cnt = 0
    for _ in pairs(conn) do cnt = cnt + 1 end
    local best = self.best[tostring(n)]
    local status
    if self.solved then
        status = "Solved in " .. self.moves .. " moves!" .. (self.newBest and "  NEW BEST" or "")
    else
        status = "Moves " .. self.moves .. "    Linked " .. cnt .. "/" .. (n * n) .. (best and ("    Best " .. best) or "")
    end
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, 0, 0, self.W, 118, KK.C.teal); K.text(bb, "Pipes", self.W / 2, 58, 56, { bold = true, color = K.WHITE })
    else K.text(bb, "Pipes", self.W / 2, 62, 56, { bold = true }); bb:paintRect(40, 105, self.W - 80, 4, K.BLACK) end
    K.text(bb, status, self.W / 2, 148, 40, {})
    local cell = math.floor(960 / n)
    local size = cell * n
    local bx = math.floor((self.W - size) / 2)
    local by = 200
    local GREY = Blitbuffer.COLOR_GRAY_8 or Blitbuffer.COLOR_GRAY_7
    for i = 1, n * n do
        local c, r = (i - 1) % n, math.floor((i - 1) / n)
        local x, y = bx + c * cell, by + r * cell
        local on = conn[i]
        local m = self.g[i]
        local th = on and math.floor(cell * 0.22) or math.floor(cell * 0.11)
        local col = on and K.BLACK or GREY
        local hc = math.floor(cell / 2)
        local cx, cy = x + hc, y + hc
        bb:paintBorder(x + 1, y + 1, cell - 2, cell - 2, 2, Blitbuffer.COLOR_GRAY_D, 0)
        local h = math.floor(th / 2)
        local R = KK and function(a, b2, c2, d) KK.fill(bb, a, b2, c2, d, on and KK.C.blue or KK.LIGHT) end or function(a, b2, c2, d) bb:paintRect(a, b2, c2, d, col) end
        if m >= 8 then R(x, cy - h, hc, th) end
        if m % 8 >= 4 then R(cx - h, cy, th, cell - hc) end
        if m % 4 >= 2 then R(cx, cy - h, cell - hc, th) end
        if m % 2 >= 1 then R(cx - h, y, th, hc) end
        R(cx - h, cy - h, th, th)
        -- dead-end cap
        local bitsn = (m % 2) + (math.floor(m / 2) % 2) + (math.floor(m / 4) % 2) + (math.floor(m / 8) % 2)
        if bitsn == 1 then
            bb:paintCircle(cx, cy, math.floor(cell * (on and 0.2 or 0.13)), col, math.floor(cell * (on and 0.2 or 0.13)))
        end
        if i == self.src then
            local s = math.floor(cell * 0.34)
            bb:paintRect(cx - s, cy - s, s * 2, s * 2, K.BLACK)
            bb:paintRect(cx - s + 6, cy - s + 6, s * 2 - 12, s * 2 - 12, K.WHITE)
            bb:paintRect(cx - s + 14, cy - s + 14, s * 2 - 28, s * 2 - 28, K.BLACK)
        end
    end
    bb:paintBorder(bx - 4, by - 4, size + 8, size + 8, 5, K.BLACK, 0)
    self:hit(bx, by, size, size, function(px, py)
        local c, r = math.floor(px / cell), math.floor(py / cell)
        if c >= 0 and c < n and r >= 0 and r < n then
            self:tapCell(r * n + c + 1)
        end
    end)
    K.text(bb, "Tap a tile to rotate it.  Connect everything to the source square.", self.W / 2, by + size + 50, 30, {})
    local bw = 130
    local y = self.H - 100 - 40
    local by2 = y
    self:button(bb, 40, by2, 220, 100, "6 x 6", function() self:newGame(6); self:refresh("full") end, { selected = n == 6 })
    self:button(bb, 280, by2, 220, 100, "8 x 8", function() self:newGame(8); self:refresh("full") end, { selected = n == 8 })
    self:button(bb, 520, by2, 260, 100, "New", function() self.newBest = false; self:newGame(n); self:refresh("full") end, { selected = self.solved })
    self:button(bb, 800, by2, 232, 100, "Exit", function() self:close() end)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pipes = function(on_close)
    math.randomseed(os.time())
    local w = Pipes:new{ on_close = on_close }
    UIManager:show(w)
end
return WidgetContainer:extend{ name = "kt_pipes", is_doc_only = false }
