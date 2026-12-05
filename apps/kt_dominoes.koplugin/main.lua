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
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(208, 48, 128, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(255, 221, 238, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(208, 48, 128, 0xFF))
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

-- ===== Dominoes (block, double-six) =====
local TARGET = 100
local PIPS = {
    { { .5, .5 } },
    { { .27, .27 }, { .73, .73 } },
    { { .27, .27 }, { .5, .5 }, { .73, .73 } },
    { { .27, .27 }, { .73, .27 }, { .27, .73 }, { .73, .73 } },
    { { .27, .27 }, { .73, .27 }, { .5, .5 }, { .27, .73 }, { .73, .73 } },
    { { .27, .22 }, { .27, .5 }, { .27, .78 }, { .73, .22 }, { .73, .5 }, { .73, .78 } },
}
local GREY = Blitbuffer.COLOR_GRAY_7
-- classic coloured pip set: one colour per value
local PIPCOL = { function(K) return K.C.blue end, function(K) return K.C.green end, function(K) return K.C.red end,
    function(K) return K.C.purple end, function(K) return K.C.orange end, function(K) return K.C.navy end }

local Dom = Game:extend{ name = "kt_dominoes_screen" }

local function pipsum(t) return t[1] + t[2] end
local function handSum(h) local s = 0; for _, t in ipairs(h) do s = s + pipsum(t) end; return s end
local function sortHand(h)
    table.sort(h, function(x, y)
        if x[1] ~= y[1] then return x[1] < y[1] end
        return x[2] < y[2]
    end)
end

-- draw a domino with its top-left at (x,y). horiz: 2s x s, else s x 2s.
function Dom:tile(bb, x, y, horiz, a, b, s, o)
    o = o or {}
    local w, h = horiz and 2 * s or s, horiz and s or 2 * s
    local bw = o.bw or 3
    local rad = math.max(4, math.floor(s * 0.16))
    local pc = o.grey and GREY or K.BLACK
    bb:paintRoundedRect(x, y, w, h, K.WHITE, rad)
    bb:paintBorder(x, y, w, h, bw, o.grey and GREY or K.BLACK, rad, true)
    if horiz then
        bb:paintRect(x + s - 1, y + math.floor(s * 0.14), 3, s - 2 * math.floor(s * 0.14), pc)
    else
        bb:paintRect(x + math.floor(s * 0.14), y + s - 1, s - 2 * math.floor(s * 0.14), 3, pc)
    end
    local pr = math.max(3, math.floor(s * 0.085))
    for half = 1, 2 do
        local v = half == 1 and a or b
        local ox = horiz and (half - 1) * s or 0
        local oy = horiz and 0 or (half - 1) * s
        if v >= 1 then
            for _, p in ipairs(PIPS[v]) do
                local KK = package.loaded["ktkit"]
                if KK and not o.grey then
                    KK.circle(bb, x + ox + math.floor(p[1] * s), y + oy + math.floor(p[2] * s), pr, PIPCOL[v](KK))
                else
                    bb:paintCircle(x + ox + math.floor(p[1] * s), y + oy + math.floor(p[2] * s), pr, pc, pr)
                end
            end
        end
    end
end

function Dom:backTile(bb, x, y, s)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.rrect(bb, x, y, s, 2 * s, KK.C.brown, 6)
        KK.rrect(bb, x + 6, y + 6, s - 12, 2 * s - 12, KK.C.orange, 4)
        return
    end
    bb:paintRoundedRect(x, y, s, 2 * s, K.BLACK, 6)
    bb:paintRoundedRect(x + 6, y + 6, s - 12, 2 * s - 12, Blitbuffer.COLOR_GRAY_9, 4)
end

function Dom:onInit()
    self.set = ktSettings("dominoes")
    local sc = self.set:readSetting("score")
    self.score = (type(sc) == "table" and sc.me and sc.opp and sc.me < TARGET and sc.opp < TARGET) and sc or { me = 0, opp = 0 }
    self.rec = self.set:readSetting("record") or { won = 0, lost = 0 }
    self:newRound()
    -- resume the round in progress
    local g = self.set:readSetting("game")
    if type(g) == "table" and type(g.hand) == "table" and type(g.opp) == "table" and type(g.line) == "table" and #g.line > 0 then
        self.hand, self.opp, self.line = g.hand, g.opp, g.line
        self.passes, self.moves, self.sel, self.over = g.passes or 0, g.moves or 0, nil, nil
        self.msg = "Round resumed — your move."
    end
end

-- every refresh keeps the round in progress (the opponent always answers at once, so it's your turn)
function Dom:refresh(mode)
    pcall(function()
        if self.over then self.set:delSetting("game")
        else self.set:saveSetting("game", { hand = self.hand, opp = self.opp, line = self.line, passes = self.passes, moves = self.moves }) end
        self.set:flush()
    end)
    return Game.refresh(self, mode)
end

function Dom:save()
    self.set:saveSetting("score", self.score)
    self.set:saveSetting("record", self.rec)
    self.set:flush()
end

function Dom:newMatch()
    self.score = { me = 0, opp = 0 }
    self:save()
    self:newRound()
end

function Dom:newRound()
    local all = {}
    for a = 0, 6 do for b = a, 6 do all[#all + 1] = { a, b } end end
    for i = #all, 2, -1 do local j = math.random(i); all[i], all[j] = all[j], all[i] end
    self.hand, self.opp, self.line = {}, {}, {}
    for i = 1, 7 do self.hand[i] = all[i]; self.opp[i] = all[7 + i] end
    sortHand(self.hand); sortHand(self.opp)
    self.sel = nil
    self.over = nil
    self.passes = 0
    self.moves = 0
    -- leader: highest double, else highest tile
    local best, who, bi
    local function consider(h, name)
        for i, t in ipairs(h) do
            local key = (t[1] == t[2] and 100 or 0) + pipsum(t) * 1 + math.max(t[1], t[2]) * 0.01
            if not best or key > best then best, who, bi = key, name, i end
        end
    end
    consider(self.hand, "me"); consider(self.opp, "opp")
    local t
    if who == "me" then t = table.remove(self.hand, bi) else t = table.remove(self.opp, bi) end
    self.line[1] = { t[1], t[2] }
    local ts = "[" .. t[1] .. "|" .. t[2] .. "]"
    if who == "me" then
        self.msg = "You led " .. ts .. " (highest). Opponent's move..."
        self:oppTurn()
    else
        self.msg = "Opponent led " .. ts .. ". Your move."
    end
end

function Dom:ends()
    return self.line[1][1], self.line[#self.line][2]
end

function Dom:canPlace(t, side)
    local l, r = self:ends()
    local e = side == "L" and l or r
    return t[1] == e or t[2] == e
end

function Dom:hasPlay(hand)
    for _, t in ipairs(hand) do
        if self:canPlace(t, "L") or self:canPlace(t, "R") then return true end
    end
    return false
end

function Dom:place(t, side)
    local l, r = self:ends()
    if side == "L" then
        if t[2] == l then table.insert(self.line, 1, { t[1], t[2] })
        else table.insert(self.line, 1, { t[2], t[1] }) end
    else
        if t[1] == r then self.line[#self.line + 1] = { t[1], t[2] }
        else self.line[#self.line + 1] = { t[2], t[1] } end
    end
    self.moves = self.moves + 1
end

function Dom:endRound(kind, winner)
    local mine, theirs = handSum(self.hand), handSum(self.opp)
    local pts, text = 0, ""
    if kind == "out" then
        if winner == "me" then
            pts = theirs; self.score.me = self.score.me + pts
            text = "You went out and score " .. pts .. "!"
        else
            pts = mine; self.score.opp = self.score.opp + pts
            text = "Opponent went out and scores " .. pts .. "."
        end
    else
        if mine < theirs then
            pts = theirs - mine; self.score.me = self.score.me + pts
            text = "Blocked! You have fewer pips (" .. mine .. " vs " .. theirs .. "): +" .. pts
        elseif theirs < mine then
            pts = mine - theirs; self.score.opp = self.score.opp + pts
            text = "Blocked! Opponent has fewer pips (" .. theirs .. " vs " .. mine .. "): +" .. pts .. " to them"
        else
            text = "Blocked with equal pips (" .. mine .. "). No score."
        end
    end
    self.over = { text = text }
    if self.score.me >= TARGET or self.score.opp >= TARGET then
        self.over.match = true
        if self.score.me >= self.score.opp then
            self.rec.won = self.rec.won + 1
            self.over.text = text .. "  YOU WIN THE MATCH!"
        else
            self.rec.lost = self.rec.lost + 1
            self.over.text = text .. "  Opponent wins the match."
        end
    end
    self:save()
    self.msg = self.over.text
end

function Dom:oppTurn()
    local cands = {}
    for i, t in ipairs(self.opp) do
        for _, side in ipairs({ "L", "R" }) do
            if self:canPlace(t, side) then cands[#cands + 1] = { i = i, side = side } end
        end
    end
    local pre = self.msg and (self.msg .. "  ") or ""
    if #cands == 0 then
        self.passes = self.passes + 1
        if self.passes >= 2 then self:endRound("block"); return end
        self.msg = "Opponent passes."
        if not self:hasPlay(self.hand) then self.msg = self.msg .. " You have no play either: tap Pass." end
        return
    end
    local bestc, bests
    for _, c in ipairs(cands) do
        local t = self.opp[c.i]
        local l, r = self:ends()
        local e = c.side == "L" and l or r
        local other = (t[1] == e) and t[2] or t[1]
        local nl, nr = l, r
        if c.side == "L" then nl = other else nr = other end
        local sc = pipsum(t) + (t[1] == t[2] and 4 or 0) + math.random() * 1.5
        for j, u in ipairs(self.opp) do
            if j ~= c.i and (u[1] == nl or u[2] == nl or u[1] == nr or u[2] == nr) then sc = sc + 1.5 end
        end
        if not bests or sc > bests then bestc, bests = c, sc end
    end
    local t = table.remove(self.opp, bestc.i)
    self:place(t, bestc.side)
    self.passes = 0
    local side = bestc.side == "L" and "left" or "right"
    self.msg = "Opponent played [" .. t[1] .. "|" .. t[2] .. "] on the " .. side .. "."
    if #self.opp == 0 then self:endRound("out", "opp"); return end
    if not self:hasPlay(self.hand) then self.msg = self.msg .. " You have no play: tap Pass." end
end

function Dom:tapTile(i)
    if self.over then return end
    self.sel = (self.sel ~= i) and i or nil
    self.msg = nil
    self:refresh("ui")
end

function Dom:tapEnd(side)
    if self.over then return end
    if not self.sel then self.msg = "Tap a tile in your hand first."; self:refresh("ui"); return end
    local t = self.hand[self.sel]
    if not self:canPlace(t, side) then
        local l, r = self:ends()
        self.msg = "[" .. t[1] .. "|" .. t[2] .. "] doesn't match the " .. (side == "L" and "left" or "right") .. " end (" .. (side == "L" and l or r) .. ")."
        self:refresh("ui")
        return
    end
    table.remove(self.hand, self.sel)
    self.sel = nil
    self:place(t, side)
    self.passes = 0
    self.msg = nil
    if #self.hand == 0 then
        self:endRound("out", "me")
        self:refresh("full")
        return
    end
    self:oppTurn()
    self:refresh((self.over or self.moves % 8 == 0) and "full" or "ui")
end

function Dom:pass()
    if self.over then return end
    if self:hasPlay(self.hand) then
        self.msg = "You still have a playable tile."
        self:refresh("ui")
        return
    end
    self.passes = self.passes + 1
    self.sel = nil
    if self.passes >= 2 then
        self:endRound("block")
        self:refresh("full")
        return
    end
    self.msg = "You pass."
    self:oppTurn()
    self:refresh(self.over and "full" or "ui")
end

-- snake layout of the line of play inside the area (ax, ay, aw)
function Dom:layoutLine(ax, ay, aw, s)
    local rowh, gap = 2 * s + 10, 4
    local out = {}
    local row, dir = 0, 1
    local cx = ax
    local rowStart = 1
    local rowsW = {}
    for i, t in ipairs(self.line) do
        local dbl = t[1] == t[2]
        local w = dbl and s or 2 * s
        local fits
        if dir == 1 then fits = cx + w <= ax + aw else fits = cx - w >= ax end
        if not fits then
            rowsW[row] = true
            row = row + 1; dir = -dir
            cx = dir == 1 and ax or (ax + aw)
        end
        local x = dir == 1 and cx or (cx - w)
        local y = ay + row * rowh
        local p = { x = x, y = y, w = w, dbl = dbl, rev = dir == -1, a = t[1], b = t[2], idx = i }
        if dbl then p.y = y + 3 else p.y = y + math.floor(s / 2) + 5 end
        out[#out + 1] = p
        cx = cx + dir * (w + gap)
    end
    -- centre a single-row line
    if row == 0 and #out > 0 then
        local last = out[#out]
        local minx, maxx = out[1].x, out[1].x + out[1].w
        for _, p in ipairs(out) do minx = math.min(minx, p.x); maxx = math.max(maxx, p.x + p.w) end
        local off = math.floor((aw - (maxx - minx)) / 2) - (minx - ax)
        for _, p in ipairs(out) do p.x = p.x + off end
    end
    return out, row + 1
end

function Dom:drawGame(bb)
    local W = self.W
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, 0, 0, W, 118, KK.C.brown); K.text(bb, "DOMINOES", W / 2, 58, 56, { bold = true, color = K.WHITE })
    else K.text(bb, "DOMINOES", W / 2, 62, 56, { bold = true }); bb:paintRect(40, 105, W - 80, 4, K.BLACK) end
    K.text(bb, "You " .. self.score.me .. "   Opponent " .. self.score.opp .. "   (first to " .. TARGET .. ")", W / 2, 148, 40, {})

    -- opponent hand
    local os_ = 30
    K.text(bb, "Opponent: " .. #self.opp .. " tiles", 40, 205, 30, { align = "l" })
    local ox = 40
    for i, t in ipairs(self.opp) do
        if self.over then
            self:tile(bb, ox, 230, false, t[1], t[2], os_, { bw = 2 })
        else
            self:backTile(bb, ox, 230, os_)
        end
        ox = ox + os_ + 6
    end

    -- line of play
    local S0 = 64
    local ay = 320
    local lh0 = 4 * (2 * S0 + 10)
    -- biggest tiles that still fit the table: large while the line is short, smaller as it grows
    local pl, rows, s
    for _, sz in ipairs({ 96, 80, 64, 48 }) do
        pl, rows = self:layoutLine(40, ay, W - 80, sz)
        s = sz
        if rows * (2 * sz + 10) <= lh0 then break end
    end
    for _, p in ipairs(pl) do
        local edge = (p.idx == 1 or p.idx == #self.line)
        local a, b = p.a, p.b
        if p.rev then a, b = b, a end
        if p.dbl then
            self:tile(bb, p.x, p.y, false, a, b, s, { bw = edge and 6 or 3 })
        else
            self:tile(bb, p.x, p.y, true, a, b, s, { bw = edge and 6 or 3 })
        end
    end
    local lh = 4 * (2 * S0 + 10)
    bb:paintRect(40, ay + lh + 2, W - 80, 2, Blitbuffer.COLOR_GRAY_D)

    -- end buttons
    local l, r = self:ends()
    local sel = self.sel and self.hand[self.sel]
    local by = ay + lh + 20
    local bw = (W - 80 - 20) / 2
    self:button(bb, 40, by, bw, 100, "Left end: " .. l, function() self:tapEnd("L") end,
        { selected = sel and self:canPlace(sel, "L"), px = 38 })
    self:button(bb, 40 + bw + 20, by, bw, 100, "Right end: " .. r, function() self:tapEnd("R") end,
        { selected = sel and self:canPlace(sel, "R"), px = 38 })

    -- message
    if self.msg then
        local m = self.msg
        local face_px = 30
        while K.textWidth(m, face_px) > W - 60 and face_px > 20 do face_px = face_px - 2 end
        K.text(bb, m, W / 2, by + 150, face_px, { bold = self.over ~= nil })
    end

    -- player's hand
    local ts = 100
    local per = math.floor((W - 80 + 8) / (ts + 8))
    local hy = by + 190
    local n = #self.hand
    for i, t in ipairs(self.hand) do
        local rowi = math.floor((i - 1) / per)
        local col = (i - 1) % per
        local cnt = math.min(per, n - rowi * per)
        local x0 = math.floor((W - (cnt * (ts + 8) - 8)) / 2)
        local x = x0 + col * (ts + 8)
        local y = hy + rowi * (2 * ts + 14)
        local playable = (not self.over) and (self:canPlace(t, "L") or self:canPlace(t, "R"))
        local selected = (self.sel == i)
        if selected then y = y - 14 end
        self:tile(bb, x, y, false, t[1], t[2], ts, { bw = selected and 8 or (playable and 5 or 3), grey = not playable and not self.over })
        self:hit(x, y, ts, 2 * ts, function() self:tapTile(i) end)
    end

    -- bottom bar
    local bh = 90
    local yb = self.H - bh - 40
    local nobtn = not self.over and not self:hasPlay(self.hand)
    local items = {}
    if self.over then
        items[#items + 1] = { self.over.match and "New Match" or "Next Round", function()
            if self.over.match then self:newMatch() else self:newRound() end
            self:refresh("full")
        end, true }
    else
        items[#items + 1] = { "Pass", function() self:pass() end, nobtn }
    end
    items[#items + 1] = { "Restart", function() self:newMatch(); self:refresh("full") end }
    items[#items + 1] = { "Exit", function() self:close() end }
    local cnt, g = #items, 16
    local w = math.floor((W - 80 - g * (cnt - 1)) / cnt)
    for i, it in ipairs(items) do
        self:button(bb, 40 + (i - 1) * (w + g), yb, w, bh, it[1], it[2], { selected = it[3], px = 34 })
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dominoes = function(on_close)
    math.randomseed(os.time())
    local w = Dom:new{ on_close = on_close }
    UIManager:show(w)
end
return WidgetContainer:extend{ name = "kt_dominoes", is_doc_only = false }
