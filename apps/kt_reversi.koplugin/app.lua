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
-- ===== Reversi =====
-- ENGINE START (rules and AI; tested by test.lua)
local N = 8
local DIRS = { {-1,-1},{0,-1},{1,-1},{-1,0},{1,0},{-1,1},{0,1},{1,1} }
local RAYS = {}   -- RAYS[idx] = list of rays (each a list of idx)
for y = 1, N do for x = 1, N do
    local rays = {}
    for _, d in ipairs(DIRS) do
        local r, cx, cy = {}, x + d[1], y + d[2]
        while cx >= 1 and cx <= N and cy >= 1 and cy <= N do
            r[#r + 1] = (cy - 1) * N + cx; cx = cx + d[1]; cy = cy + d[2]
        end
        if #r >= 2 then rays[#rays + 1] = r end
    end
    RAYS[(y - 1) * N + x] = rays
end end

local WEIGHTS = {
    100, -20,  10,   5,   5,  10, -20, 100,
    -20, -50,  -2,  -2,  -2,  -2, -50, -20,
     10,  -2,   1,   1,   1,   1,  -2,  10,
      5,  -2,   1,   0,   0,   1,  -2,   5,
      5,  -2,   1,   0,   0,   1,  -2,   5,
     10,  -2,   1,   1,   1,   1,  -2,  10,
    -20, -50,  -2,  -2,  -2,  -2, -50, -20,
    100, -20,  10,   5,   5,  10, -20, 100,
}

local function flipsFor(b, idx, me)
    if b[idx] ~= 0 then return nil end
    local op = 3 - me
    local out
    local rays = RAYS[idx]
    for ri = 1, #rays do
        local r = rays[ri]
        if b[r[1]] == op then
            local k = 2
            while k <= #r and b[r[k]] == op do k = k + 1 end
            if k <= #r and b[r[k]] == me then
                out = out or {}
                for j = 1, k - 1 do out[#out + 1] = r[j] end
            end
        end
    end
    return out
end

local function legalMoves(b, me)
    local res = {}
    for i = 1, 64 do
        if b[i] == 0 then
            local f = flipsFor(b, i, me)
            if f then res[#res + 1] = { i, f } end
        end
    end
    return res
end

local function count(b)
    local bl, wh = 0, 0
    for i = 1, 64 do if b[i] == 1 then bl = bl + 1 elseif b[i] == 2 then wh = wh + 1 end end
    return bl, wh
end

local function newBoard()
    local b = {}
    for i = 1, 64 do b[i] = 0 end
    -- the four centre squares d4, e4, d5, e5 (index = (row - 1) * 8 + column)
    b[28] = 2; b[37] = 2; b[29] = 1; b[36] = 1
    return b
end

local function evaluate(b, me, myMoves, opMoves)
    local s = 0
    local op = 3 - me
    for i = 1, 64 do
        local v = b[i]
        if v == me then s = s + WEIGHTS[i] elseif v == op then s = s - WEIGHTS[i] end
    end
    return s + 6 * (myMoves - opMoves)
end

-- negamax with alpha-beta; returns score from `me` perspective
local function search(b, me, depth, alpha, beta, passed)
    local moves = legalMoves(b, me)
    if #moves == 0 then
        local opm = legalMoves(b, 3 - me)
        if #opm == 0 then
            local bl, wh = count(b)
            local diff = (me == 1) and (bl - wh) or (wh - bl)
            return diff * 1000
        end
        if depth <= 0 then return evaluate(b, me, 0, #opm) end
        return -search(b, 3 - me, depth - 1, -beta, -alpha, true)
    end
    if depth <= 0 then
        return evaluate(b, me, #moves, #legalMoves(b, 3 - me))
    end
    -- simple move ordering: best positional weight first
    table.sort(moves, function(a, c) return WEIGHTS[a[1]] > WEIGHTS[c[1]] end)
    for _, m in ipairs(moves) do
        local idx, fl = m[1], m[2]
        b[idx] = me
        for j = 1, #fl do b[fl[j]] = me end
        local sc = -search(b, 3 - me, depth - 1, -beta, -alpha, false)
        b[idx] = 0
        for j = 1, #fl do b[fl[j]] = 3 - me end
        if sc > alpha then alpha = sc end
        if alpha >= beta then break end
    end
    return alpha
end

-- ENGINE END
local LEVELS = { { "Easy", 1 }, { "Normal", 3 }, { "Hard", 5 } }

local function chooseAI(b, me, level)
    local moves = legalMoves(b, me)
    if #moves == 0 then return nil end
    local depth = LEVELS[level][2]
    if level == 1 then
        -- shallow with some randomness
        local pick = moves[math.random(#moves)]
        if math.random() < 0.5 then
            local best, bs = nil, -1e9
            for _, m in ipairs(moves) do
                local sc = #m[2] + WEIGHTS[m[1]] * 0.2
                if sc > bs then best, bs = m, sc end
            end
            pick = best
        end
        return pick
    end
    local empties = 0
    for i = 1, 64 do if b[i] == 0 then empties = empties + 1 end end
    if empties <= 8 then depth = depth + 3 end
    local best, bs = nil, -1e18
    local alpha = -1e18
    table.sort(moves, function(a, c) return WEIGHTS[a[1]] > WEIGHTS[c[1]] end)
    for _, m in ipairs(moves) do
        local idx, fl = m[1], m[2]
        b[idx] = me
        for j = 1, #fl do b[fl[j]] = me end
        local sc = -search(b, 3 - me, depth - 1, -1e18, -alpha, false)
        b[idx] = 0
        for j = 1, #fl do b[fl[j]] = 3 - me end
        if sc > bs then best, bs = m, sc end
        if sc > alpha then alpha = sc end
    end
    return best
end

local Reversi = Game:extend{ name = "kt_reversi_screen" }

function Reversi:onInit()
    self.set = ktSettings("reversi")
    self.mode = self.set:readSetting("mode") or "ai"      -- "ai" | "two"
    self.level = self.set:readSetting("level") or 2
    local sb = self.set:readSetting("board")
    if type(sb) == "table" and #sb == 64 then
        self.b = sb
        self.turn = self.set:readSetting("turn") or 1
        self.last = self.set:readSetting("last")
    else
        self:reset(true)
    end
    self:updateStatus()
    if self.mode == "ai" and self.turn == 2 and not self.over then self:scheduleAI() end
end

function Reversi:save()
    self.set:saveSetting("mode", self.mode); self.set:saveSetting("level", self.level)
    self.set:saveSetting("board", self.b); self.set:saveSetting("turn", self.turn)
    self.set:saveSetting("last", self.last)
    self.set:flush()
end

function Reversi:reset(nosave)
    self.hist = {}
    self.b = newBoard(); self.turn = 1; self.last = nil; self.over = false; self.busy = false
    self.msg = nil
    self:updateStatus()
    if not nosave then self:save() end
end

function Reversi:names()
    if self.mode == "ai" then return "You (Black)", "Computer (White)" end
    return "Black", "White"
end

function Reversi:updateStatus()
    local bl, wh = count(self.b)
    local n1, n2 = self:names()
    local mine = #legalMoves(self.b, self.turn)
    if mine == 0 and #legalMoves(self.b, 3 - self.turn) == 0 then
        self.over = true
        if bl > wh then self.status = (self.mode == "ai" and "You win!" or "Black wins!") .. "  " .. bl .. " - " .. wh
        elseif wh > bl then self.status = (self.mode == "ai" and "Computer wins." or "White wins!") .. "  " .. bl .. " - " .. wh
        else self.status = "Draw  " .. bl .. " - " .. wh end
    else
        self.over = false
        local who = (self.turn == 1) and n1 or n2
        if self.mode == "ai" and self.turn == 2 then self.status = "Computer is thinking..."
        else self.status = who .. " to move" end
        if self.msg then self.status = self.msg end
    end
end

function Reversi:play(idx, fl)
    local me = self.turn
    self.b[idx] = me
    for j = 1, #fl do self.b[fl[j]] = me end
    self.last = idx
    self.moves_done = (self.moves_done or 0) + 1
    -- next turn (handle pass)
    local nxt = 3 - me
    self.msg = nil
    if #legalMoves(self.b, nxt) == 0 and #legalMoves(self.b, me) > 0 then
        local n1, n2 = self:names()
        self.msg = ((nxt == 1) and n1 or n2):gsub(" %b()", "") .. " must pass"
        nxt = me
    end
    self.turn = nxt
    self:updateStatus()
    self:save()
end

function Reversi:scheduleAI()
    self.busy = true
    UIManager:scheduleIn(0.3, function()
        if not self.busy then return end
        local m = chooseAI(self.b, 2, self.level)
        self.busy = false
        if m then self:play(m[1], m[2]) end
        self:refresh(((self.moves_done or 0) % 10 == 0) and "full" or "ui")
        if not self.over and self.mode == "ai" and self.turn == 2 then self:scheduleAI() end
    end)
end

function Reversi:cellTap(idx)
    if self.busy or self.over then return end
    if self.mode == "ai" and self.turn ~= 1 then return end
    local fl = flipsFor(self.b, idx, self.turn)
    if not fl then return end
    -- take back: the position before this move (the computer's reply goes with it)
    self.hist = self.hist or {}
    local copy = {}
    for i = 1, 64 do copy[i] = self.b[i] end
    self.hist[#self.hist + 1] = { b = copy, turn = self.turn, last = self.last, msg = self.msg }
    self:play(idx, fl)
    self:refresh()
    if self.mode == "ai" and not self.over and self.turn == 2 then
        self:scheduleAI()
    end
end

function Reversi:takeBack()
    if self.busy then return end
    local h = self.hist and table.remove(self.hist)
    if not h then self.msg = "Nothing to take back"; self:updateStatus(); self.msg = nil; return self:refresh() end
    self.b, self.turn, self.last, self.msg = h.b, h.turn, h.last, h.msg
    self:updateStatus(); self:save(); self:refresh()
end

function Reversi:disc(bb, cx, cy, r, color)
    if color == 1 then
        bb:paintCircle(cx, cy, r, K.BLACK, r)
    else
        bb:paintCircle(cx, cy, r, K.BLACK, r)
        bb:paintCircle(cx, cy, r - 5, K.WHITE, r - 5)
    end
end

function Reversi:drawGame(bb)
    self:header(bb, "Reversi", self.status)
    local cell = 120
    local bx = math.floor((self.W - cell * N) / 2)
    local by = 215
    -- board
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, bx, by, cell * N, cell * N, KK.C.felt) else bb:paintRect(bx, by, cell * N, cell * N, K.G3) end
    for i = 0, N do
        bb:paintRect(bx + i * cell - 1, by, 3, cell * N + 1, K.BLACK)
        bb:paintRect(bx, by + i * cell - 1, cell * N + 1, 3, K.BLACK)
    end
    bb:paintBorder(bx - 4, by - 4, cell * N + 8, cell * N + 8, 6, K.BLACK, 0)
    local legal = {}
    if not self.over and not self.busy and (self.mode == "two" or self.turn == 1) then
        for _, m in ipairs(legalMoves(self.b, self.turn)) do legal[m[1]] = true end
    end
    for y = 1, N do for x = 1, N do
        local idx = (y - 1) * N + x
        local cx, cy = bx + (x - 1) * cell + math.floor(cell / 2), by + (y - 1) * cell + math.floor(cell / 2)
        local v = self.b[idx]
        if v ~= 0 then
            self:disc(bb, cx, cy, 46, v)
            if self.last == idx then
                local c = (v == 1) and K.WHITE or K.BLACK
                bb:paintRect(cx - 9, cy - 9, 18, 18, c)
            end
        elseif legal[idx] then
            bb:paintCircle(cx, cy, 16, K.BLACK, 16)
        end
    end end
    self:hit(bx, by, cell * N, cell * N, function(px, py)
        local x, y = math.floor(px / cell) + 1, math.floor(py / cell) + 1
        self:cellTap((y - 1) * N + x)
    end)
    -- scores
    local bl, wh = count(self.b)
    local sy = by + cell * N + 60
    self:disc(bb, bx + 50, sy, 30, 1)
    K.text(bb, tostring(bl), bx + 100, sy, 52, { bold = true, align = "l" })
    local n1, n2 = self:names()
    K.text(bb, (self.turn == 1 and not self.over) and "< to move" or "", bx + 195, sy, 30, { align = "l" })
    self:disc(bb, bx + cell * N - 50, sy, 30, 2)
    K.text(bb, tostring(wh), bx + cell * N - 100, sy, 52, { bold = true, align = "r" })
    K.text(bb, (self.turn == 2 and not self.over) and "to move >" or "", bx + cell * N - 195, sy, 30, { align = "r" })
    -- bottom bar
    local lvl = LEVELS[self.level][1]
    self:bottomBar(bb, {
        { "↶ Back", function() self:takeBack() end },
        { "New", function() self:reset(); if self.mode=="ai" then end; self:refresh("full") end },
        { self.mode == "ai" and "vs AI" or "2 Players", function()
            self.mode = (self.mode == "ai") and "two" or "ai"
            self.busy = false
            self:reset(); self:refresh("full") end },
        { lvl, function()
            self.level = self.level % #LEVELS + 1; self:save(); self:refresh() end },
        { "Exit", function() self:close() end },
    }, 110)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local w = Reversi:new{ on_close = on_close }
    UIManager:show(w)
    if w.mode == "ai" and w.turn == 2 and not w.over then w:scheduleAI() end
end
return __kt_app
