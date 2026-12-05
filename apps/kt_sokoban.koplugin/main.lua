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

-- ===== Sokoban =====
local LEVELS = {
{ "First Push", {
"#######",
"#@ $ .#",
"#######" } },
{ "Two Down", {
"######",
"#    #",
"# $$ #",
"# .. #",
"#  @ #",
"######" } },
{ "Corner Cut", {
"#######",
"#  .  #",
"# $#  #",
"#@ $ .#",
"#######" } },
{ "Side Step", {
" ######",
"##    #",
"#  $  #",
"# $@$ #",
"# . . #",
"#  .  #",
"#######" } },
{ "Three Row", {
"########",
"#      #",
"# $$$  #",
"#@     #",
"#  ... #",
"########" } },
{ "The Gap", {
"#########",
"#   #   #",
"# $   . #",
"#@$ # . #",
"#   #   #",
"#########" } },
{ "Ring", {
"########",
"#  .   #",
"# $$ # #",
"#@ .#  #",
"#      #",
"########" } },
{ "Cross Roads", {
"  ###  ",
"  #.#  ",
"###$###",
"#.$@$.#",
"###$###",
"  #.#  ",
"  ###  " } },
{ "Warehouse", {
"########",
"#  #   #",
"# $ $  #",
"#  #. .#",
"#@ ### #",
"#      #",
"########" } },
{ "Long Haul", {
"##########",
"#@       #",
"# $$ ##  #",
"#        #",
"#   ## . #",
"#      . #",
"##########" } },
{ "Pocket", {
"  #####",
"###   #",
"#. $  #",
"#.$@# #",
"### # #",
"  #   #",
"  #####" } },
{ "Four Corners", {
"#######",
"#.   .#",
"# $ $ #",
"#  @  #",
"# $ $ #",
"#.   .#",
"#######" } },
{ "Staircase", {
"#######",
"#@ #  #",
"# $ . #",
"#  $# #",
"##  . #",
"#  $  #",
"#   . #",
"#######" } },
{ "Bottleneck", {
"#########",
"#   #   #",
"# $ #   #",
"#@$   . #",
"# $ # . #",
"#   # . #",
"#########" } },
{ "Grand Finale", {
"########",
"#  .   #",
"# $ #$ #",
"#.$@ . #",
"# $ #  #",
"#  . # #",
"########" } },
}

local DIRS4 = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

local Soko = Game:extend{ name = "kt_sokoban_screen" }

function Soko:onInit()
    self.set = ktSettings("sokoban")
    self.solved = self.set:readSetting("solved") or {}
    self.menu = false
    local g = self.set:readSetting("game") -- the level in progress: replay its moves
    self:load(tonumber(self.set:readSetting("level")) or 1)
    if type(g) == "table" and g.lv == self.lv and type(g.path) == "string" then
        local D = { u = "up", d = "down", l = "left", r = "right" }
        self.replaying = true -- (no file write per replayed move)
        for ch in g.path:gmatch(".") do if not D[ch] or not self:step(D[ch]) then break end end
        self.replaying = false
        self.resumed = #self.hist > 0
        self:keepPath()
    end
end

-- the moves made in this level, one letter each (state.lua "game"; gone once solved or restarted)
function Soko:keepPath()
    if self.replaying then return end
    local t = {}
    for i, h in ipairs(self.hist) do t[i] = h.dir:sub(1, 1) end
    if self.won or #t == 0 then self.set:delSetting("game")
    else self.set:saveSetting("game", { lv = self.lv, path = table.concat(t) }) end
    self.set:flush()
end

function Soko:save()
    self.set:saveSetting("solved", self.solved)
    self.set:saveSetting("level", self.lv)
    self.set:flush()
end

function Soko:load(n)
    if n < 1 or n > #LEVELS then n = 1 end
    self.lv = n
    local rows = LEVELS[n][2]
    local W = 0
    for _, r in ipairs(rows) do if #r > W then W = #r end end
    self.gw, self.gh = W, #rows
    self.wall, self.goal, self.box = {}, {}, {}
    for y = 1, self.gh do
        local r = rows[y] .. string.rep(" ", W - #rows[y])
        for x = 1, W do
            local ch = r:sub(x, x)
            local i = (y - 1) * W + x
            if ch == "#" then self.wall[i] = true end
            if ch == "." or ch == "*" or ch == "+" then self.goal[i] = true end
            if ch == "$" or ch == "*" then self.box[i] = true end
            if ch == "@" or ch == "+" then self.pl = i end
        end
    end
    -- inside region (flood from player ignoring boxes) so the outside is left blank
    self.inside = {}
    local q, qi = { self.pl }, 1
    self.inside[self.pl] = true
    while qi <= #q do
        local c = q[qi]; qi = qi + 1
        local cx, cy = (c - 1) % W + 1, math.floor((c - 1) / W) + 1
        for _, d in pairs(DIRS4) do
            local nx, ny = cx + d[1], cy + d[2]
            if nx >= 1 and nx <= W and ny >= 1 and ny <= self.gh then
                local ni = (ny - 1) * W + nx
                if not self.wall[ni] and not self.inside[ni] then self.inside[ni] = true; q[#q + 1] = ni end
            end
        end
    end
    self.hist = {}
    self.moves, self.pushes = 0, 0
    self.won = false
    self.menu = false
    self.set:delSetting("game") -- a fresh start of a level
    self:save()
end

function Soko:checkWin()
    for i in pairs(self.box) do if not self.goal[i] then return false end end
    return true
end

function Soko:step(dir)
    if self.won then return false end
    local d = DIRS4[dir]
    local W = self.gw
    local px, py = (self.pl - 1) % W + 1, math.floor((self.pl - 1) / W) + 1
    local tx, ty = px + d[1], py + d[2]
    if tx < 1 or tx > W or ty < 1 or ty > self.gh then return false end
    local t = (ty - 1) * W + tx
    if self.wall[t] then return false end
    local pushed = false
    if self.box[t] then
        local bx, by = tx + d[1], ty + d[2]
        if bx < 1 or bx > W or by < 1 or by > self.gh then return false end
        local b = (by - 1) * W + bx
        if self.wall[b] or self.box[b] then return false end
        self.box[t] = nil; self.box[b] = true
        pushed = true
        self.pushes = self.pushes + 1
    end
    self.pl = t
    self.moves = self.moves + 1
    self.hist[#self.hist + 1] = { dir = dir, pushed = pushed }
    if self:checkWin() then
        self.won = true
        local prev = self.solved[self.lv]
        if not prev or self.moves < prev then self.solved[self.lv] = self.moves end
        self:save()
    end
    self:keepPath()
    return true
end

function Soko:undo()
    local h = table.remove(self.hist)
    if not h then return end
    local d = DIRS4[h.dir]
    local W = self.gw
    local px, py = (self.pl - 1) % W + 1, math.floor((self.pl - 1) / W) + 1
    local from = (py - d[2] - 1) * W + (px - d[1])
    if h.pushed then
        local bpos = (py + d[2] - 1) * W + (px + d[1])
        self.box[bpos] = nil; self.box[self.pl] = true
        self.pushes = self.pushes - 1
    end
    self.pl = from
    self.moves = self.moves - 1
    self.won = false
    self:keepPath()
end

function Soko:solvedCount()
    local n = 0
    for i = 1, #LEVELS do if self.solved[i] then n = n + 1 end end
    return n
end

function Soko:drawCell(bb, x, y, c, i)
    local half = math.floor(c / 2)
    local cx, cy = x + half, y + half
    if self.wall[i] then
        local KK = package.loaded["ktkit"]
        if KK then KK.fill(bb, x, y, c, c, KK.rgb(0xA0, 0x48, 0x28)); KK.fill(bb, x, y + math.floor(c / 2) - 1, c, 3, KK.C.lbrown)
        else
        bb:paintRect(x, y, c, c, K.G1)
        bb:paintRect(x, y + math.floor(c / 2) - 1, c, 3, K.G3)
        end
        bb:paintRect(x + math.floor(c / 4), y, 3, half, K.G3)
        bb:paintRect(x + math.floor(3 * c / 4), y + half, 3, half, K.G3)
        return
    end
    if not self.inside[i] then return end
    bb:paintRect(x, y, c, c, K.WHITE)
    bb:paintBorder(x, y, c, c, 1, Blitbuffer.COLOR_GRAY_D, 0)
    local onGoal = self.goal[i]
    if onGoal then
        K.diamond(bb, cx, cy, math.floor(c * 0.28), K.BLACK)
        K.diamond(bb, cx, cy, math.floor(c * 0.28) - 4, K.WHITE)
    end
    if self.box[i] then
        local m = math.floor(c * 0.1)
        local s = c - 2 * m
        if onGoal then
            bb:paintRect(x + m, y + m, s, s, K.BLACK)
            bb:paintBorder(x + m + 5, y + m + 5, s - 10, s - 10, 3, K.WHITE, 0)
            K.line(bb, x + m + 12, y + m + 12, x + m + s - 12, y + m + s - 12, 4, K.WHITE)
            K.line(bb, x + m + s - 12, y + m + 12, x + m + 12, y + m + s - 12, 4, K.WHITE)
        else
            bb:paintRect(x + m, y + m, s, s, K.G3)
            bb:paintBorder(x + m, y + m, s, s, 6, K.BLACK, 0)
            K.line(bb, x + m + 12, y + m + 12, x + m + s - 12, y + m + s - 12, 4, K.BLACK)
            K.line(bb, x + m + s - 12, y + m + 12, x + m + 12, y + m + s - 12, 4, K.BLACK)
        end
    end
    if self.pl == i then
        local r = math.floor(c * 0.34)
        bb:paintCircle(cx, cy, r, K.BLACK, r)
        bb:paintCircle(cx, cy, r - 6, K.WHITE, r - 6)
        bb:paintCircle(cx, cy, math.floor(r / 2), K.BLACK, math.floor(r / 2))
    end
end

function Soko:drawMenu(bb)
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, 0, 0, self.W, 128, KK.C.green); K.text(bb, "Sokoban", self.W / 2, 64, 60, { bold = true, color = K.WHITE })
    else K.text(bb, "Sokoban", self.W / 2, 70, 60, { bold = true }); bb:paintRect(40, 118, self.W - 80, 4, K.BLACK) end
    K.text(bb, "Select level  (" .. self:solvedCount() .. "/" .. #LEVELS .. " solved)", self.W / 2, 175, 40, {})
    local cols, gap = 3, 24
    local w = math.floor((self.W - 80 - gap * (cols - 1)) / cols)
    local h = 150
    for i = 1, #LEVELS do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        local x, y = 40 + col * (w + gap), 225 + row * (h + 14)
        self:button(bb, x, y, w, h, "", function() self:load(i); self:refresh("full") end, { selected = (i == self.lv) })
        local fg = (i == self.lv) and K.WHITE or K.BLACK
        K.text(bb, tostring(i) .. (self.solved[i] and "  ✓" or ""), x + w / 2, y + 48, 52, { bold = true, color = fg })
        K.text(bb, LEVELS[i][1], x + w / 2, y + 108, 30, { color = fg })
    end
    self:bottomBar(bb, {
        { "Back to game", function() self.menu = false; self:refresh("full") end },
        { "Exit", function() self:close() end },
    }, 110)
end

function Soko:drawGame(bb)
    if self.menu then return self:drawMenu(bb) end
    local status = string.format("Level %d: %s   Moves %d  Pushes %d", self.lv, LEVELS[self.lv][1], self.moves, self.pushes)
    self:header(bb, "Sokoban", status)
    local areaTop, areaH = 215, 660
    local c = math.min(110, math.floor((self.W - 60) / self.gw), math.floor(areaH / self.gh))
    local bw, bh = c * self.gw, c * self.gh
    local bx = math.floor((self.W - bw) / 2)
    local by = areaTop + math.floor((areaH - bh) / 2)
    for y = 1, self.gh do for x = 1, self.gw do
        local i = (y - 1) * self.gw + x
        self:drawCell(bb, bx + (x - 1) * c, by + (y - 1) * c, c, i)
    end end
    -- tap an adjacent cell to step there
    self:hit(bx, by, bw, bh, function(px, py)
        local tx, ty = math.floor(px / c) + 1, math.floor(py / c) + 1
        local W = self.gw
        local ppx, ppy = (self.pl - 1) % W + 1, math.floor((self.pl - 1) / W) + 1
        local dx, dy = tx - ppx, ty - ppy
        local dir
        if dx == 0 and dy == -1 then dir = "up" elseif dx == 0 and dy == 1 then dir = "down"
        elseif dy == 0 and dx == -1 then dir = "left" elseif dy == 0 and dx == 1 then dir = "right" end
        if dir and self:step(dir) then self:refresh() end
    end)
    -- d-pad or solved banner
    local bwid, bhei = 190, 125
    local cx = math.floor(self.W / 2)
    if self.won then
        K.text(bb, "Solved in " .. self.moves .. " moves!", self.W / 2, 930, 54, { bold = true })
        local nxt = (self.lv < #LEVELS) and "Next level" or "First level"
        self:button(bb, cx - 260, 1010, 520, 140, nxt, function()
            self:load(self.lv % #LEVELS + 1); self:refresh("full") end, { px = 46, selected = true })
    else
        local arrows = { up = "↑", down = "↓", left = "←", right = "→" }
        local function pad(dir, x, y)
            self:button(bb, x, y, bwid, bhei, arrows[dir], function()
                if self:step(dir) then self:refresh() end
            end, { px = 70 })
        end
        pad("up", cx - bwid / 2, 905)
        pad("left", cx - bwid - bwid / 2 - 14, 1044)
        pad("down", cx - bwid / 2, 1044)
        pad("right", cx + bwid / 2 + 14, 1044)
    end
    self:bottomBar(bb, {
        { "Undo", function() self:undo(); self:refresh() end },
        { "Restart", function() self:load(self.lv); self:refresh("full") end },
        { "Levels", function() self.menu = true; self:refresh("full") end },
        { "Exit", function() self:close() end },
    }, 110)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sokoban = function(on_close)
    local w = Soko:new{ on_close = on_close }
    UIManager:show(w)
end
return WidgetContainer:extend{ name = "kt_sokoban", is_doc_only = false }
