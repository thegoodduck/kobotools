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

-- ===== SameGame =====
local COLS, ROWS = 10, 12
local CELL = 88
local NSYM = 4

local Same = Game:extend{ name = "kt_samegame_screen" }

local function newBoard()
    local g = {}
    for i = 1, COLS * ROWS do g[i] = math.random(NSYM) end
    return g
end

local function idx(c, r) return (r - 1) * COLS + c end

-- find the group containing (c, r): returns list of indices
local function groupAt(g, c, r)
    local v = g[idx(c, r)]
    if not v or v == 0 then return {} end
    local seen, out, stack = { [idx(c, r)] = true }, {}, { { c, r } }
    while #stack > 0 do
        local cur = table.remove(stack)
        local cc, rr = cur[1], cur[2]
        out[#out + 1] = idx(cc, rr)
        local nb = { { cc - 1, rr }, { cc + 1, rr }, { cc, rr - 1 }, { cc, rr + 1 } }
        for _, n in ipairs(nb) do
            local nc, nr = n[1], n[2]
            if nc >= 1 and nc <= COLS and nr >= 1 and nr <= ROWS then
                local i = idx(nc, nr)
                if not seen[i] and g[i] == v then seen[i] = true; stack[#stack + 1] = { nc, nr } end
            end
        end
    end
    return out
end

local function hasMoves(g)
    for r = 1, ROWS do for c = 1, COLS do
        local v = g[idx(c, r)]
        if v ~= 0 then
            if c < COLS and g[idx(c + 1, r)] == v then return true end
            if r < ROWS and g[idx(c, r + 1)] == v then return true end
        end
    end end
    return false
end

-- gravity then collapse empty columns to the left
local function settle(g)
    for c = 1, COLS do
        local w = ROWS
        for r = ROWS, 1, -1 do
            local v = g[idx(c, r)]
            if v ~= 0 then
                if w ~= r then g[idx(c, w)] = v; g[idx(c, r)] = 0 end
                w = w - 1
            end
        end
    end
    local wc = 1
    for c = 1, COLS do
        if g[idx(c, ROWS)] ~= 0 then
            if wc ~= c then
                for r = 1, ROWS do g[idx(wc, r)] = g[idx(c, r)]; g[idx(c, r)] = 0 end
            end
            wc = wc + 1
        end
    end
end

local function remaining(g)
    local n = 0
    for i = 1, COLS * ROWS do if g[i] ~= 0 then n = n + 1 end end
    return n
end

function Same:onInit()
    self.set = ktSettings("samegame")
    self.best = self.set:readSetting("best") or 0
    local sb = self.set:readSetting("board")
    if type(sb) == "table" and #sb == COLS * ROWS then
        self.g = sb
        self.score = self.set:readSetting("score") or 0
        self.undoStack = {}
    else
        self:newGame(true)
    end
    self:check()
end

function Same:save()
    self.set:saveSetting("best", self.best)
    self.set:saveSetting("board", self.g)
    self.set:saveSetting("score", self.score)
    self.set:flush()
end

function Same:newGame(nosave)
    repeat self.g = newBoard() until hasMoves(self.g)
    self.score = 0
    self.undoStack = {}
    self.over = false
    self.clears = 0
    if not nosave then self:save() end
end

function Same:check()
    self.over = not hasMoves(self.g)
    if self.score > self.best then self.best = self.score; self.newBest = true end
end

function Same:tapCell(c, r)
    if self.over then return end
    local grp = groupAt(self.g, c, r)
    if #grp < 2 then return end
    local snap = {}
    for i = 1, COLS * ROWS do snap[i] = self.g[i] end
    self.undoStack[#self.undoStack + 1] = { g = snap, score = self.score }
    if #self.undoStack > 30 then table.remove(self.undoStack, 1) end
    for _, i in ipairs(grp) do self.g[i] = 0 end
    self.score = self.score + (#grp - 2) * (#grp - 2)
    settle(self.g)
    self.clears = (self.clears or 0) + 1
    self:check()
    self:save()
    self:refresh((self.clears % 8 == 0 or self.over) and "full" or "ui")
end

function Same:undo()
    local u = table.remove(self.undoStack)
    if not u then return end
    self.g = u.g
    self.score = u.score
    self.over = false
    self:save()
end

function Same:drawSym(bb, v, cx, cy)
    local KK = package.loaded["ktkit"]
    if KK then
        local col = ({ KK.C.red, KK.C.blue, KK.C.green, KK.C.yellow, KK.C.purple })[v] or KK.C.orange
        if v == 1 then KK.circle(bb, cx, cy, 30, KK.BLACK); KK.circle(bb, cx, cy, 27, col)
        elseif v == 2 then KK.circle(bb, cx, cy, 30, KK.BLACK); KK.circle(bb, cx, cy, 27, col); KK.circle(bb, cx, cy, 12, KK.WHITE)
        elseif v == 3 then KK.poly(bb, { cx, cy - 31, cx + 31, cy + 25, cx - 31, cy + 25 }, col)
        else KK.fill(bb, cx - 25, cy - 25, 50, 50, KK.BLACK); KK.fill(bb, cx - 22, cy - 22, 44, 44, col) end
        return
    end
    if v == 1 then
        bb:paintCircle(cx, cy, 28, K.BLACK, 28)
    elseif v == 2 then
        bb:paintCircle(cx, cy, 28, K.BLACK, 28)
        bb:paintCircle(cx, cy, 17, K.WHITE, 17)
    elseif v == 3 then
        K.triangle(bb, cx, cy + 2, 31, K.BLACK)
    else
        bb:paintRect(cx - 24, cy - 24, 48, 48, K.BLACK)
        bb:paintRect(cx - 14, cy - 14, 28, 28, K.WHITE)
        bb:paintRect(cx - 7, cy - 7, 14, 14, K.BLACK)
    end
end

function Same:drawGame(bb)
    local left = remaining(self.g)
    local status
    if self.over then
        status = (left == 0 and "Board cleared!  " or "No moves left.  ") .. "Score " .. self.score
        if self.score >= self.best and self.score > 0 then status = status .. "  NEW BEST" end
    else
        status = "Score " .. self.score .. "    Best " .. self.best .. "    Left " .. left
    end
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, 0, 0, self.W, 118, KK.C.purple); K.text(bb, "SAMEGAME", self.W / 2, 58, 56, { bold = true, color = K.WHITE })
    else K.text(bb, "SAMEGAME", self.W / 2, 62, 56, { bold = true }); bb:paintRect(40, 105, self.W - 80, 4, K.BLACK) end
    K.text(bb, status, self.W / 2, 148, 40, {})
    local bx = math.floor((self.W - CELL * COLS) / 2)
    local by = 190
    bb:paintRect(bx, by, CELL * COLS, CELL * ROWS, K.WHITE)
    for r = 1, ROWS do for c = 1, COLS do
        local v = self.g[idx(c, r)]
        local x, y = bx + (c - 1) * CELL, by + (r - 1) * CELL
        if v ~= 0 then
            bb:paintBorder(x + 3, y + 3, CELL - 6, CELL - 6, 2, Blitbuffer.COLOR_GRAY_9, 8, true)
            self:drawSym(bb, v, x + CELL / 2, y + CELL / 2)
        end
    end end
    bb:paintBorder(bx - 4, by - 4, CELL * COLS + 8, CELL * ROWS + 8, 5, K.BLACK, 0)
    self:hit(bx, by, CELL * COLS, CELL * ROWS, function(px, py)
        self:tapCell(math.floor(px / CELL) + 1, math.floor(py / CELL) + 1)
    end)
    self:bottomBar(bb, {
        { "New Game", function() self:newGame(); self:refresh("full") end, self.over },
        { "Undo", function() self:undo(); self:refresh("full") end },
        { "Exit", function() self:close() end },
    }, 100)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.samegame = function(on_close)
    math.randomseed(os.time())
    local w = Same:new{ on_close = on_close }
    UIManager:show(w)
end
return WidgetContainer:extend{ name = "kt_samegame", is_doc_only = false }
