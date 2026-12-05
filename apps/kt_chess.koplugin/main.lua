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
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(32, 144, 48, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(221, 245, 221, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(32, 144, 48, 0xFF))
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
-- ===== Chess engine =====
-- ENGINE START
-- 10x12 mailbox: idx = 21 + r*10 + c, r=0 is rank 8 (top), c=0 is file a. 99 = off board.
-- pieces: +1..+6 white P N B R Q K, -1..-6 black. 0 empty.
local bit = require("bit")
local band, bnot = bit.band, bit.bnot
local OFFB = 99
local PV = { 100, 320, 330, 500, 900, 20000 }
local PST = {
    { 0,0,0,0,0,0,0,0, 50,50,50,50,50,50,50,50, 10,10,20,30,30,20,10,10, 5,5,10,25,25,10,5,5,
      0,0,0,20,20,0,0,0, 5,-5,-10,0,0,-10,-5,5, 5,10,10,-20,-20,10,10,5, 0,0,0,0,0,0,0,0 },
    { -50,-40,-30,-30,-30,-30,-40,-50, -40,-20,0,0,0,0,-20,-40, -30,0,10,15,15,10,0,-30, -30,5,15,20,20,15,5,-30,
      -30,0,15,20,20,15,0,-30, -30,5,10,15,15,10,5,-30, -40,-20,0,5,5,0,-20,-40, -50,-40,-30,-30,-30,-30,-40,-50 },
    { -20,-10,-10,-10,-10,-10,-10,-20, -10,0,0,0,0,0,0,-10, -10,0,5,10,10,5,0,-10, -10,5,5,10,10,5,5,-10,
      -10,0,10,10,10,10,0,-10, -10,10,10,10,10,10,10,-10, -10,5,0,0,0,0,5,-10, -20,-10,-10,-10,-10,-10,-10,-20 },
    { 0,0,0,0,0,0,0,0, 5,10,10,10,10,10,10,5, -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5,
      -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5, -5,0,0,0,0,0,0,-5, 0,0,0,5,5,0,0,0 },
    { -20,-10,-10,-5,-5,-10,-10,-20, -10,0,0,0,0,0,0,-10, -10,0,5,5,5,5,0,-10, -5,0,5,5,5,5,0,-5,
      0,0,5,5,5,5,0,-5, -10,5,5,5,5,5,0,-10, -10,0,5,0,0,0,0,-10, -20,-10,-10,-5,-5,-10,-10,-20 },
    { -30,-40,-40,-50,-50,-40,-40,-30, -30,-40,-40,-50,-50,-40,-40,-30, -30,-40,-40,-50,-50,-40,-40,-30,
      -30,-40,-40,-50,-50,-40,-40,-30, -20,-30,-30,-40,-40,-30,-30,-20, -10,-20,-20,-20,-20,-20,-20,-10,
      20,20,0,0,0,0,20,20, 20,30,10,0,0,10,30,20 },
}
local PSTW, PSTB = {}, {}
for p = 1, 6 do
    PSTW[p], PSTB[p] = {}, {}
    for r = 0, 7 do for c = 0, 7 do
        local sq = 21 + r * 10 + c
        PSTW[p][sq] = PV[p] + PST[p][r * 8 + c + 1]
        PSTB[p][sq] = PV[p] + PST[p][(7 - r) * 8 + c + 1]
    end end
end
local function pv(piece, sq)
    if piece > 0 then return PSTW[piece][sq] else return -PSTB[-piece][sq] end
end

local KN = { -21, -19, -12, -8, 8, 12, 19, 21 }
local DB = { -11, -9, 9, 11 }
local DR = { -10, -1, 1, 10 }
local DK = { -11, -9, 9, 11, -10, -1, 1, 10 }
local RMASK = { [91] = 2, [98] = 1, [95] = 3, [21] = 8, [28] = 4, [25] = 12 }
local MATE = 100000

local function newState()
    local S = { b = {}, side = 1, castle = 15, ep = 0, hm = 0, score = 0, k = { [1] = 95, [-1] = 25 } }
    local b = S.b
    for i = 1, 120 do b[i] = OFFB end
    for r = 0, 7 do for c = 0, 7 do b[21 + r * 10 + c] = 0 end end
    local back = { 4, 2, 3, 5, 6, 3, 2, 4 }
    for c = 0, 7 do
        b[21 + c] = -back[c + 1]; b[31 + c] = -1; b[81 + c] = 1; b[91 + c] = back[c + 1]
    end
    local sc = 0
    for sq = 21, 98 do if b[sq] ~= 0 and b[sq] ~= OFFB then sc = sc + pv(b[sq], sq) end end
    S.score = sc
    return S
end

local function attacked(b, sq, by)
    if by == 1 then
        if b[sq + 9] == 1 or b[sq + 11] == 1 then return true end
    else
        if b[sq - 9] == -1 or b[sq - 11] == -1 then return true end
    end
    local kn, ki = 2 * by, 6 * by
    for i = 1, 8 do if b[sq + KN[i]] == kn then return true end end
    for i = 1, 8 do if b[sq + DK[i]] == ki then return true end end
    local bi, ro, qu = 3 * by, 4 * by, 5 * by
    for i = 1, 4 do
        local d = DB[i]
        local s = sq + d
        while b[s] == 0 do s = s + d end
        local v = b[s]
        if v == bi or v == qu then return true end
    end
    for i = 1, 4 do
        local d = DR[i]
        local s = sq + d
        while b[s] == 0 do s = s + d end
        local v = b[s]
        if v == ro or v == qu then return true end
    end
    return false
end

local function inCheck(S, side) return attacked(S.b, S.k[side], -side) end

local function byScore(a, c) return a.sc > c.sc end

-- pseudo-legal moves. move = { f, t, pr (5 = queen) or nil, fl (0 normal, 1 ep, 2 castle, 3 double push), sc }
local function gen(S, capsOnly)
    local b, side = S.b, S.side
    local ml, n = {}, 0
    for sq = 21, 98 do
        local p = b[sq]
        if p ~= 0 and p ~= OFFB and (p > 0) == (side > 0) then
            local t = p * side
            if t == 1 then
                local fw = -10 * side
                local startLo = (side == 1) and 81 or 31
                local promoLo = (side == 1) and 21 or 91
                local to = sq + fw
                local promo = (to >= promoLo and to <= promoLo + 7)
                if b[to] == 0 and (promo or not capsOnly) then
                    n = n + 1; ml[n] = { f = sq, t = to, pr = promo and 5 or nil, fl = 0, sc = promo and 80 or 0 }
                    if sq >= startLo and sq <= startLo + 7 and b[to + fw] == 0 and not capsOnly then
                        n = n + 1; ml[n] = { f = sq, t = to + fw, fl = 3, sc = 0 }
                    end
                end
                for dd = -1, 1, 2 do
                    local tt = sq + fw + dd
                    local q = b[tt]
                    if q ~= 0 and q ~= OFFB and (q > 0) ~= (side > 0) then
                        n = n + 1; ml[n] = { f = sq, t = tt, pr = promo and 5 or nil, fl = 0, sc = 10 * math.abs(q) - 1 + (promo and 80 or 0) }
                    elseif q == 0 and tt == S.ep then
                        n = n + 1; ml[n] = { f = sq, t = tt, fl = 1, sc = 9 }
                    end
                end
            elseif t == 2 or t == 6 then
                local dirs = (t == 2) and KN or DK
                for i = 1, 8 do
                    local tt = sq + dirs[i]
                    local q = b[tt]
                    if q == 0 then
                        if not capsOnly then n = n + 1; ml[n] = { f = sq, t = tt, fl = 0, sc = 0 } end
                    elseif q ~= OFFB and (q > 0) ~= (side > 0) then
                        n = n + 1; ml[n] = { f = sq, t = tt, fl = 0, sc = 10 * math.abs(q) - t }
                    end
                end
                if t == 6 and not capsOnly then
                    local home = (side == 1) and 95 or 25
                    if sq == home then
                        local ks, qs = (side == 1) and 1 or 4, (side == 1) and 2 or 8
                        if band(S.castle, ks) ~= 0 and b[home + 1] == 0 and b[home + 2] == 0 and b[home + 3] == 4 * side
                           and not attacked(b, home, -side) and not attacked(b, home + 1, -side) then
                            n = n + 1; ml[n] = { f = sq, t = home + 2, fl = 2, sc = 1 }
                        end
                        if band(S.castle, qs) ~= 0 and b[home - 1] == 0 and b[home - 2] == 0 and b[home - 3] == 0
                           and b[home - 4] == 4 * side
                           and not attacked(b, home, -side) and not attacked(b, home - 1, -side) then
                            n = n + 1; ml[n] = { f = sq, t = home - 2, fl = 2, sc = 1 }
                        end
                    end
                end
            else
                local dirs
                if t == 3 then dirs = DB elseif t == 4 then dirs = DR else dirs = DK end
                for i = 1, #dirs do
                    local d = dirs[i]
                    local tt = sq + d
                    while b[tt] == 0 do
                        if not capsOnly then n = n + 1; ml[n] = { f = sq, t = tt, fl = 0, sc = 0 } end
                        tt = tt + d
                    end
                    local q = b[tt]
                    if q ~= OFFB and (q > 0) ~= (side > 0) then
                        n = n + 1; ml[n] = { f = sq, t = tt, fl = 0, sc = 10 * math.abs(q) - t }
                    end
                end
            end
        end
    end
    return ml
end

local function make(S, m)
    local b, side = S.b, S.side
    local f, t = m.f, m.t
    local p = b[f]
    local capsq = t
    if m.fl == 1 then capsq = t + 10 * side end
    local cap = b[capsq]
    local u = { cap = cap, capsq = capsq, castle = S.castle, ep = S.ep, hm = S.hm, score = S.score, p = p }
    local sc = S.score
    if cap ~= 0 then sc = sc - pv(cap, capsq); b[capsq] = 0 end
    local np = p
    if m.pr then np = m.pr * side end
    b[f] = 0; b[t] = np
    sc = sc - pv(p, f) + pv(np, t)
    if m.fl == 2 then
        local rf, rt
        if t > f then rf, rt = t + 1, t - 1 else rf, rt = t - 2, t + 1 end
        local rk = b[rf]; b[rf] = 0; b[rt] = rk
        sc = sc - pv(rk, rf) + pv(rk, rt)
    end
    if p == 6 * side then S.k[side] = t end
    local cr = S.castle
    local mk = RMASK[f]; if mk then cr = band(cr, bnot(mk)) end
    mk = RMASK[t]; if mk then cr = band(cr, bnot(mk)) end
    S.castle = cr
    if m.fl == 3 then S.ep = (f + t) / 2 else S.ep = 0 end
    if p == side or cap ~= 0 then S.hm = 0 else S.hm = S.hm + 1 end
    S.score = sc
    S.side = -side
    return u
end

local function unmake(S, m, u)
    local b = S.b
    local side = -S.side
    local f, t = m.f, m.t
    b[f] = u.p; b[t] = 0
    if u.cap ~= 0 then b[u.capsq] = u.cap end
    if m.fl == 2 then
        local rf, rt
        if t > f then rf, rt = t + 1, t - 1 else rf, rt = t - 2, t + 1 end
        b[rf] = b[rt]; b[rt] = 0
    end
    if u.p == 6 * side then S.k[side] = f end
    S.castle, S.ep, S.hm, S.score = u.castle, u.ep, u.hm, u.score
    S.side = side
end

local function legalMoves(S)
    local out = {}
    local ml = gen(S, false)
    local side = S.side
    for i = 1, #ml do
        local m = ml[i]
        local u = make(S, m)
        if not attacked(S.b, S.k[side], -side) then out[#out + 1] = m end
        unmake(S, m, u)
    end
    return out
end

local function qsearch(S, alpha, beta, ctx, qd)
    ctx.nodes = ctx.nodes + 1
    if ctx.nodes > ctx.cap or (ctx.nodes % 256 == 0 and os.clock() > ctx.deadline) then ctx.abort = true; return 0 end
    local stand = S.side * S.score
    if stand >= beta then return stand end
    if stand > alpha then alpha = stand end
    if qd <= 0 then return alpha end
    local ml = gen(S, true)
    table.sort(ml, byScore)
    local side = S.side
    for i = 1, #ml do
        local m = ml[i]
        local u = make(S, m)
        if not attacked(S.b, S.k[side], -side) then
            local sc = -qsearch(S, -beta, -alpha, ctx, qd - 1)
            unmake(S, m, u)
            if ctx.abort then return 0 end
            if sc >= beta then return sc end
            if sc > alpha then alpha = sc end
        else
            unmake(S, m, u)
        end
    end
    return alpha
end

local function negamax(S, depth, alpha, beta, ply, ctx)
    if depth <= 0 then return qsearch(S, alpha, beta, ctx, 3) end
    ctx.nodes = ctx.nodes + 1
    if ctx.nodes > ctx.cap or (ctx.nodes % 256 == 0 and os.clock() > ctx.deadline) then ctx.abort = true; return 0 end
    local ml = gen(S, false)
    table.sort(ml, byScore)
    local side = S.side
    local legal, best = 0, -MATE - 1
    for i = 1, #ml do
        local m = ml[i]
        local u = make(S, m)
        if attacked(S.b, S.k[side], -side) then
            unmake(S, m, u)
        else
            legal = legal + 1
            local sc = -negamax(S, depth - 1, -beta, -alpha, ply + 1, ctx)
            unmake(S, m, u)
            if ctx.abort then return 0 end
            if sc > best then best = sc end
            if sc > alpha then alpha = sc end
            if alpha >= beta then break end
        end
    end
    if legal == 0 then
        if attacked(S.b, S.k[side], -side) then return -MATE + ply end
        return 0
    end
    return best
end

-- levels: depth, node cap, seconds
local LEVELS = {
    { "Easy", 1, 4000, 1.0 },
    { "Normal", 2, 8000, 1.5 },
    { "Hard", 3, 14000, 1.8 },
}

local function think(S, level)
    local ml = legalMoves(S)
    if #ml == 0 then return nil end
    if #ml == 1 then return ml[1] end
    local cfg = LEVELS[level] or LEVELS[2]
    local side = S.side
    table.sort(ml, byScore)
    if level == 1 then
        local ctx = { nodes = 0, cap = 1e9, deadline = 1e18, abort = false }
        local scs, bestsc = {}, -1e9
        for i = 1, #ml do
            local u = make(S, ml[i])
            scs[i] = -qsearch(S, -1e9, 1e9, ctx, 2)
            unmake(S, ml[i], u)
            if scs[i] > bestsc then bestsc = scs[i] end
        end
        local pool = {}
        for i = 1, #ml do if scs[i] >= bestsc - 70 then pool[#pool + 1] = ml[i] end end
        return pool[math.random(#pool)]
    end
    local best = ml[1]
    for d = 1, cfg[2] do
        local ctx
        if d == 1 then ctx = { nodes = 0, cap = 1e9, deadline = 1e18, abort = false }
        else ctx = { nodes = 0, cap = cfg[3], deadline = os.clock() + cfg[4], abort = false } end
        local alpha, iterBest = -MATE - 1, nil
        for i = 1, #ml do
            local m = ml[i]
            local u = make(S, m)
            local sc = -negamax(S, d - 1, -MATE - 1, -alpha, 1, ctx)
            unmake(S, m, u)
            if ctx.abort then break end
            if sc > alpha or not iterBest then alpha = math.max(alpha, sc); iterBest = (sc >= alpha) and m or iterBest end
        end
        if ctx.abort then break end
        if iterBest then
            best = iterBest
            for i = 1, #ml do if ml[i] == best then table.remove(ml, i); break end end
            table.insert(ml, 1, best)
        end
        if alpha >= MATE - 100 then break end
    end
    return best
end
-- ENGINE END

-- ===== Chess UI =====
local CELL = 120
local FILES = "abcdefgh"
local GL_OUT = { "♙", "♘", "♗", "♖", "♕", "♔" }
local GL_FILL = { "♟", "♞", "♝", "♜", "♛", "♚" }
local LETTERS = { "P", "N", "B", "R", "Q", "K" }

local function hasChessGlyphs()
    local ok, res = pcall(function()
        local face = K.face(60)
        if face.ftsize:hasGlyph(0x265A) and face.ftsize:hasGlyph(0x2654) then return true end
        for _, font in pairs(Font.fallbacks) do
            local fb = Font:getFace(font, face.orig_size)
            if fb and fb.ftsize:hasGlyph(0x265A) and fb.ftsize:hasGlyph(0x2654) then return true end
        end
        return false
    end)
    return ok and res or false
end
local GLYPHS = hasChessGlyphs()

local function sqName(idx)
    local k = idx - 21
    local r, c = math.floor(k / 10), k % 10
    return FILES:sub(c + 1, c + 1) .. tostring(8 - r)
end

local MODES = { "white", "black", "two" }
local MODE_LABEL = { white = "You: White", black = "You: Black", two = "2 Players" }

local Chess = Game:extend{ name = "kt_chess_screen" }

function Chess:onInit()
    self.set = ktSettings("chess")
    self.mode = self.set:readSetting("mode") or "white"
    self.level = self.set:readSetting("level") or 2
    if not MODE_LABEL[self.mode] then self.mode = "white" end
    if type(self.level) ~= "number" or self.level < 1 or self.level > #LEVELS then self.level = 2 end
    self:reset(true)
    local saved = self.set:readSetting("moves")
    if type(saved) == "table" then
        for i = 1, #saved - 2, 3 do
            local want
            for _, m in ipairs(self.legal) do
                if m.f == saved[i] and m.t == saved[i + 1] and (m.pr or 0) == saved[i + 2] then want = m; break end
            end
            if not want then break end
            self:push(want)
            self.legal = legalMoves(self.S)
        end
    end
    self:updateStatus()
end

function Chess:human()
    if self.mode == "white" then return 1 elseif self.mode == "black" then return -1 end
    return nil
end

function Chess:save()
    self.set:saveSetting("mode", self.mode); self.set:saveSetting("level", self.level)
    local flat = {}
    for _, h in ipairs(self.hist) do
        flat[#flat + 1] = h.m.f; flat[#flat + 1] = h.m.t; flat[#flat + 1] = h.m.pr or 0
    end
    self.set:saveSetting("moves", flat)
    self.set:flush()
end

function Chess:posKey()
    local S = self.S
    return table.concat(S.b, ",", 21, 98) .. "|" .. S.side .. "|" .. S.castle .. "|" .. S.ep
end

function Chess:reset(nosave)
    self.S = newState()
    self.hist = {}
    self.keys = { self:posKey() }
    self.sel = nil
    self.last = nil
    self.over = false
    self.busy = false
    self.token = (self.token or 0) + 1
    self.legal = legalMoves(self.S)
    self:updateStatus()
    if not nosave then self:save() end
end

function Chess:push(m)
    local u = make(self.S, m)
    self.hist[#self.hist + 1] = { m = m, u = u, cap = u.cap ~= 0 }
    self.keys[#self.keys + 1] = self:posKey()
    self.last = m
end

function Chess:insufficient()
    local cnt, minor = 0, 0
    for sq = 21, 98 do
        local p = self.S.b[sq]
        if p ~= 0 and p ~= 99 then
            local a = math.abs(p)
            if a ~= 6 then
                cnt = cnt + 1
                if a == 2 or a == 3 then minor = minor + 1 end
            end
        end
    end
    return cnt == 0 or (cnt == 1 and minor == 1)
end

function Chess:sideName(side)
    local nm = (side == 1) and "White" or "Black"
    local h = self:human()
    if h then return (side == h) and ("You (" .. nm .. ")") or ("Computer (" .. nm .. ")") end
    return nm
end

function Chess:updateStatus()
    local S = self.S
    self.legal = legalMoves(S)
    local chk = inCheck(S, S.side)
    self.check = chk
    self.over = false
    local h = self:human()
    if #self.legal == 0 then
        self.over = true
        if chk then
            local winner = -S.side
            local wn = (winner == 1) and "White" or "Black"
            if h then
                self.status = "Checkmate - " .. ((winner == h) and "you win!" or "computer wins.")
            else
                self.status = "Checkmate - " .. wn .. " wins!"
            end
        else
            self.status = "Stalemate - draw"
        end
        return
    end
    local reps = 0
    local cur = self.keys[#self.keys]
    for _, k in ipairs(self.keys) do if k == cur then reps = reps + 1 end end
    if S.hm >= 100 then self.over = true; self.status = "Draw - 50-move rule"; return end
    if reps >= 3 then self.over = true; self.status = "Draw - threefold repetition"; return end
    if self:insufficient() then self.over = true; self.status = "Draw - insufficient material"; return end
    local who
    if h and S.side == h then who = "Your move" elseif h then who = "Computer thinking..."
    else who = ((S.side == 1) and "White" or "Black") .. " to move" end
    self.status = who .. (chk and " - CHECK" or "")
end

function Chess:afterMove()
    self.sel = nil
    self:updateStatus()
    self:save()
end

function Chess:scheduleAI()
    if self.over then return end
    self.busy = true
    local tok = self.token
    UIManager:scheduleIn(0.3, function()
        if tok ~= self.token or not self.busy then return end
        local m = think(self.S, self.level)
        self.busy = false
        if m then
            self:push(m)
            self:afterMove()
        end
        self:refresh((#self.hist % 10 == 0) and "full" or "ui")
    end)
end

function Chess:needAI()
    local h = self:human()
    return h and not self.over and self.S.side ~= h
end

function Chess:cellTap(idx)
    if self.busy or self.over then return end
    local h = self:human()
    if h and self.S.side ~= h then return end
    local b = self.S.b
    if self.sel then
        for _, m in ipairs(self.legal) do
            if m.f == self.sel and m.t == idx then
                self:push(m)
                self:afterMove()
                self:refresh()
                if self:needAI() then self:scheduleAI() end
                return
            end
        end
    end
    local p = b[idx]
    if p ~= 0 and p ~= 99 and (p > 0) == (self.S.side > 0) and idx ~= self.sel then
        self.sel = idx
    else
        self.sel = nil
    end
    self:refresh()
end

function Chess:undo()
    if self.busy then
        self.busy = false; self.token = self.token + 1
    end
    if #self.hist == 0 then return end
    local function pop()
        local h = table.remove(self.hist)
        unmake(self.S, h.m, h.u)
        table.remove(self.keys)
    end
    pop()
    local hm = self:human()
    if hm and self.S.side ~= hm and #self.hist > 0 then pop() end
    self.last = self.hist[#self.hist] and self.hist[#self.hist].m or nil
    self.sel = nil
    self:updateStatus()
    self:save()
    if self:needAI() then self:scheduleAI() end
end

function Chess:drawPiece(bb, p, cx, cy)
    local a = math.abs(p)
    if GLYPHS then
        local dy = 4
        if p < 0 then
            K.text(bb, GL_FILL[a], cx, cy + dy, 140, {})
        else
            K.text(bb, GL_FILL[a], cx, cy + dy, 140, { color = K.WHITE })
            K.text(bb, GL_OUT[a], cx, cy + dy, 140, {})
        end
    else
        if p < 0 then
            bb:paintCircle(cx, cy, 46, K.BLACK, 46)
            K.text(bb, LETTERS[a], cx, cy, 60, { bold = true, color = K.WHITE })
        else
            bb:paintCircle(cx, cy, 46, K.BLACK, 46)
            bb:paintCircle(cx, cy, 41, K.WHITE, 41)
            K.text(bb, LETTERS[a], cx, cy, 60, { bold = true })
        end
    end
end

function Chess:drawGame(bb)
    self:header(bb, "CHESS", self.status)
    local flip = (self.mode == "black")
    local bx = math.floor((self.W - CELL * 8) / 2)
    local by = 215
    local S = self.S
    local targets = {}
    if self.sel then
        for _, m in ipairs(self.legal) do if m.f == self.sel then targets[m.t] = true end end
    end
    for r = 0, 7 do for c = 0, 7 do
        local idx = 21 + r * 10 + c
        local dx, dyy = c, r
        if flip then dx, dyy = 7 - c, 7 - r end
        local x, y = bx + dx * CELL, by + dyy * CELL
        local dark = (r + c) % 2 == 1
        local KK = package.loaded["ktkit"]
        if KK then KK.fill(bb, x, y, CELL, CELL, dark and KK.rgb(0x76, 0x96, 0x56) or KK.rgb(0xEE, 0xEE, 0xD2))
        else bb:paintRect(x, y, CELL, CELL, dark and Blitbuffer.COLOR_GRAY_B or K.WHITE) end
        local last = self.last
        if last and (last.f == idx or last.t == idx) then
            bb:paintBorder(x + 3, y + 3, CELL - 6, CELL - 6, 4, K.G2, 0)
        end
        local p = self.S.b[idx]
        if self.check and p == 6 * S.side then
            bb:paintBorder(x + 2, y + 2, CELL - 4, CELL - 4, 8, K.BLACK, 0)
        end
        if self.sel == idx then
            bb:paintBorder(x + 2, y + 2, CELL - 4, CELL - 4, 9, K.BLACK, 0)
        end
        if p ~= 0 then self:drawPiece(bb, p, x + CELL / 2, y + CELL / 2) end
        if targets[idx] then
            if p ~= 0 then
                bb:paintBorder(x + 8, y + 8, CELL - 16, CELL - 16, 6, K.BLACK, 0)
            else
                bb:paintCircle(x + CELL / 2, y + CELL / 2, 15, K.BLACK, 15)
            end
        end
        if dx == 0 then K.text(bb, tostring(8 - r), x + 6, y + 15, 22, { align = "l", color = K.G1 }) end
        if dyy == 7 then K.text(bb, FILES:sub(c + 1, c + 1), x + CELL - 6, y + CELL - 15, 22, { align = "r", color = K.G1 }) end
    end end
    bb:paintBorder(bx - 4, by - 4, CELL * 8 + 8, CELL * 8 + 8, 5, K.BLACK, 0)
    self:hit(bx, by, CELL * 8, CELL * 8, function(px, py)
        local dx, dyy = math.floor(px / CELL), math.floor(py / CELL)
        if dx < 0 or dx > 7 or dyy < 0 or dyy > 7 then return end
        local c, r = dx, dyy
        if flip then c, r = 7 - dx, 7 - dyy end
        self:cellTap(21 + r * 10 + c)
    end)
    -- last move line
    local line = ""
    local lh = self.hist[#self.hist]
    if lh then
        line = "Last: " .. sqName(lh.m.f) .. (lh.cap and "x" or "-") .. sqName(lh.m.t)
            .. (lh.m.pr and "=Q" or "") .. "   (move " .. math.ceil(#self.hist / 2) .. ")"
    end
    K.text(bb, line, self.W / 2, by + CELL * 8 + 34, 32, {})
    -- buttons
    local bw, gap = 300, 28
    local x0 = math.floor((self.W - (bw * 3 + gap * 2)) / 2)
    local y1 = by + CELL * 8 + 66
    local bh = 84
    self:button(bb, x0, y1, bw, bh, "New Game", function() self:reset(); self:refresh("full"); if self:needAI() then self:scheduleAI() end end, { px = 32 })
    self:button(bb, x0 + bw + gap, y1, bw, bh, "Undo", function() self:undo(); self:refresh() end, { px = 32 })
    self:button(bb, x0 + 2 * (bw + gap), y1, bw, bh, LEVELS[self.level][1], function()
        self.level = self.level % #LEVELS + 1; self:save(); self:refresh() end, { px = 32 })
    local y2 = y1 + bh + 16
    self:button(bb, x0, y2, bw * 2 + gap, bh, MODE_LABEL[self.mode], function()
        local i = 1
        for k, v in ipairs(MODES) do if v == self.mode then i = k end end
        self.mode = MODES[i % #MODES + 1]
        self:reset(); self:refresh("full")
        if self:needAI() then self:scheduleAI() end
    end, { px = 32 })
    self:button(bb, x0 + 2 * (bw + gap), y2, bw, bh, "Exit", function() self:close() end, { px = 32 })
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chess = function(on_close)
    math.randomseed(os.time())
    local w = Chess:new{ on_close = on_close }
    UIManager:show(w)
    if w:needAI() then w:scheduleAI() end
end
return WidgetContainer:extend{ name = "kt_chess", is_doc_only = false }
