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
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(208, 32, 32, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(255, 224, 224, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(208, 32, 32, 0xFF))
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
-- ===== Nonogram (Picross) =====
local PUZZLES = {
 { "Heart", {
   ".##....##.", "####..####", "##########", "##########", "##########",
   ".########.", "..######..", "...####...", "....##....", ".........." } },
 { "House", {
   "....##....", "...####...", "..######..", ".########.", "##########",
   ".#......#.", ".#.####.#.", ".#.#..#.#.", ".#.#..#.#.", ".########." } },
 { "Tree", {
   "....##....", "...####...", "..######..", ".########.", "...####...",
   "..######..", ".########.", "##########", "....##....", "....##...." } },
 { "Cat", {
   "##......##", "###....###", "##########", "##########", "#.##..##.#",
   "##########", "####..####", "#.#.##.#.#", "##########", ".########." } },
 { "Fish", {
   "..........", "...###....", ".#######.#", "##.#####.#", "#########.",
   "#########.", ".#######.#", "...###..##", "..........", ".........." } },
 { "Star", {
   "....##....", "....##....", "...####...", "##########", ".########.",
   "..######..", "..######..", ".###..###.", ".##....##.", ".#......#." } },
 { "Sailboat", {
   "....#.....", "....##....", "....###...", "....####..", "....#####.",
   "....######", "....#.....", "##########", ".########.", "..######.." } },
 { "Mug", {
   "...#..#...", "..#..#....", "..........", ".#######..", ".#######.#",
   ".#######.#", ".#######.#", "..#####.#.", "..#####...", ".########." } },
 { "Butterfly", {
   "##......##", "###....###", "####..####", ".###..###.", "..######..",
   "..######..", ".###..###.", "####..####", "###....###", "##......##" } },
 { "Smiley", {
   "..######..", ".#......#.", "#..#..#..#", "#........#", "#........#",
   "#.#....#.#", "#..####..#", ".#......#.", "..######..", ".........." } },
 { "Key", {
   "..####....", ".#....#...", ".#....#...", "..####....", "...##.....",
   "...##.....", "...####...", "...##.....", "...####...", "...##....." } },
 { "Trophy", {
   ".########.", "##.####.##", "#..####..#", "#..####..#", "##.####.##",
   ".########.", "...####...", "....##....", "....##....", "..######.." } },
 { "Rocket", {
   "....##....", "...####...", "..######..", "..##..##..", "..######..",
   "..######..", ".########.", "##.####.##", "#..####..#", "...#..#..." } },
 { "Umbrella", {
   "....##....", "..######..", ".########.", "##########", "#.##.##.##",
   "....##....", "....##....", "....##....", ".#..##....", "..##......" } },
 { "Arrow", {
   "..........", "......#...", "......##..", "......###.", "##########",
   "##########", "......###.", "......##..", "......#...", ".........." } },
 { "Cactus", {
   "....##....", "....##....", ".##.##....", ".##.##.##.", ".##.##.##.",
   ".##.##.##.", ".#########", ".#########", "....##....", "...####..." } },
 { "Mushroom", {
   "..######..", ".########.", "##.####.##", "##########", "##########",
   "...####...", "...####...", "...####...", "...####...", "..######.." } },
 { "Anchor", {
   "....##....", "...#..#...", "....##....", "..######..", "....##....",
   "....##....", "#...##...#", "##..##..##", ".########.", "..######.." } },
 { "Crescent", {
   "...####...", "..###.....", ".###......", ".###......", "###.......",
   "###.......", ".###......", ".###......", "..###.....", "...####..." } },
 { "Apple", {
   ".....##...", "....##....", "..##.##...", ".########.", "##########",
   "##########", "##########", ".########.", "..######..", "...#..#..." } },
 { "Diamond", {
   "....##....", "...#..#...", "..#....#..", ".#..##..#.", "#..####..#",
   "#..####..#", ".#..##..#.", "..#....#..", "...#..#...", "....##...." } },
 { "Hourglass", {
   "##########", ".########.", "..######..", "...####...", "....##....",
   "....##....", "...####...", "..######..", ".########.", "##########" } },
 { "Castle", {
   "#.#.##.#.#", "##########", ".########.", "..######..", "..######..",
   "..######..", "..######..", ".########.", "##########", "##########" } },
 { "Flower", {
   "....##....", "..##..##..", ".#..##..#.", ".#.####.#.", ".#..##..#.",
   "..##..##..", "....##....", "....##....", "..###.....", ".....###.." } },
 { "Plus", { "..#..", "..#..", "#####", "..#..", "..#.." } },
 { "Mini Heart", { ".#.#.", "#####", "#####", ".###.", "..#.." } },
 { "Smile", { ".#.#.", ".#.#.", ".....", "#...#", ".###." } },
 { "Up arrow", { "..#..", ".###.", "#####", "..#..", "..#.." } },
 { "Cup", { "#####", "#...#", "#...#", ".###.", "#####" } },
 { "Mini Hourglass", { "#####", ".###.", "..#..", ".###.", "#####" } },
}

local function runs(cells, n, get)
    local out, cnt = {}, 0
    for i = 1, n do
        if get(i) == 1 then cnt = cnt + 1
        elseif cnt > 0 then out[#out + 1] = cnt; cnt = 0 end
    end
    if cnt > 0 then out[#out + 1] = cnt end
    if #out == 0 then out[1] = 0 end
    return out
end

local function sameRuns(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

-- precompute clues
for _, p in ipairs(PUZZLES) do
    local rows = p[2]
    local n = #rows
    p.n = n
    p.rc, p.cc = {}, {}
    for y = 1, n do p.rc[y] = runs(nil, n, function(x) return rows[y]:sub(x, x) == "#" and 1 or 0 end) end
    for x = 1, n do p.cc[x] = runs(nil, n, function(y) return rows[y]:sub(x, x) == "#" and 1 or 0 end) end
end

local NG = Game:extend{ name = "kt_nonogram_screen" }

function NG:onInit()
    self.set = ktSettings("nonogram")
    self.saved = self.set:readSetting("grids") or {}
    self.solvedset = self.set:readSetting("solved") or {}
    self.cur = self.set:readSetting("cur")
    if self.cur and PUZZLES[self.cur] then
        self.view = "play"
        self:load(self.cur)
    else
        self.view = "pick"
    end
end

function NG:save()
    if self.cur then self.saved[tostring(self.cur)] = table.concat(self.g) end
    self.set:saveSetting("grids", self.saved); self.set:saveSetting("solved", self.solvedset)
    self.set:saveSetting("cur", self.cur)
    self.set:flush()
end

function NG:load(id)
    self.cur = id
    local p = PUZZLES[id]
    local n = p.n
    self.g = {}
    local s = self.saved[tostring(id)]
    for i = 1, n * n do
        local c = s and tonumber(s:sub(i, i)) or 0
        self.g[i] = c
    end
    self.won = self:check()
    self.hist = {} -- undo: copies of the grid before each change
    self:save()
end
function NG:pushUndo()
    local c = {}
    for i, v in ipairs(self.g) do c[i] = v end
    self.hist[#self.hist + 1] = c
    if #self.hist > 300 then table.remove(self.hist, 1) end
end
function NG:undo()
    local c = self.hist and table.remove(self.hist)
    if not c or self.won then return end
    self.g = c
    self:save(); self:refresh("ui")
end

function NG:cell(x, y) return self.g[(y - 1) * PUZZLES[self.cur].n + x] end

function NG:rowOk(y)
    local p = PUZZLES[self.cur]
    return sameRuns(runs(nil, p.n, function(x) return self:cell(x, y) end), p.rc[y])
end
function NG:colOk(x)
    local p = PUZZLES[self.cur]
    return sameRuns(runs(nil, p.n, function(y) return self:cell(x, y) end), p.cc[x])
end

function NG:check()
    local p = PUZZLES[self.cur]
    for i = 1, p.n do if not self:rowOk(i) or not self:colOk(i) then return false end end
    return true
end

function NG:tapCell(x, y)
    if self.won then return end
    local n = PUZZLES[self.cur].n
    local i = (y - 1) * n + x
    self:pushUndo()
    self.g[i] = (self.g[i] + 1) % 3
    self.won = self:check()
    if self.won then self.solvedset[tostring(self.cur)] = true end
    self:save()
    self:refresh(self.won and "full" or "ui")
end

function NG:drawClues(bb, p, gx, gy, cell, fs)
    local n = p.n
    for x = 1, n do
        local clue = p.cc[x]
        local ok = self:colOk(x) and self:check_started()
        for k = #clue, 1, -1 do
            local cy = gy - 14 - (#clue - k) * (fs + 8) - fs / 2
            K.text(bb, tostring(clue[k]), gx + (x - 1) * cell + cell / 2, cy, fs, { bold = true, color = ok and K.G2 or K.BLACK })
        end
    end
    for y = 1, n do
        local clue = p.rc[y]
        local ok = self:rowOk(y) and self:check_started()
        local xr = gx - 14
        for k = #clue, 1, -1 do
            local s = tostring(clue[k])
            local w = K.textWidth(s, fs, true)
            K.text(bb, s, xr - w, gy + (y - 1) * cell + cell / 2, fs, { bold = true, align = "l", color = ok and K.G2 or K.BLACK })
            xr = xr - w - 14
        end
    end
end

function NG:check_started()
    for i = 1, #self.g do if self.g[i] == 1 then return true end end
    return false
end

function NG:drawPlay(bb)
    local p = PUZZLES[self.cur]
    local n = p.n
    local status
    if self.won then status = "Solved!  It's a " .. p[1] .. "."
    else status = "Puzzle " .. self.cur .. " (" .. n .. "x" .. n .. ")   tap: filled > X > empty" end
    self:header(bb, "NONOGRAM", status)
    local cell = (n == 10) and 88 or 130
    local fs = (n == 10) and 34 or 46
    -- clue extents
    local maxc, maxr = 1, 0
    for i = 1, n do maxc = math.max(maxc, #p.cc[i]) end
    for y = 1, n do
        local w = 14
        for _, v in ipairs(p.rc[y]) do w = w + K.textWidth(tostring(v), fs, true) + 14 end
        maxr = math.max(maxr, w)
    end
    local clueH = maxc * (fs + 8) + 18
    local total = cell * n
    local gx = math.floor((self.W - (maxr + total)) / 2) + maxr
    local gy = 215 + clueH + ((n == 10) and 0 or 40)
    -- shading of clue bands
    for i = 1, n do
        if i % 2 == 0 then
            bb:paintRect(gx + (i - 1) * cell, gy - clueH, cell, clueH - 6, K.G3)
            bb:paintRect(gx - maxr, gy + (i - 1) * cell, maxr - 6, cell, K.G3)
        end
    end
    self:drawClues(bb, p, gx, gy, cell, fs)
    -- cells
    for y = 1, n do for x = 1, n do
        local v = self:cell(x, y)
        local cx, cy = gx + (x - 1) * cell, gy + (y - 1) * cell
        local KK = package.loaded["ktkit"]
        if v == 1 and KK then KK.fill(bb, cx + 5, cy + 5, cell - 9, cell - 9, KK.C.navy)
        elseif v == 1 then bb:paintRect(cx + 5, cy + 5, cell - 9, cell - 9, K.BLACK)
        elseif v == 2 then
            local m = math.floor(cell * 0.28)
            K.line(bb, cx + m, cy + m, cx + cell - m, cy + cell - m, 5, K.G1)
            K.line(bb, cx + cell - m, cy + m, cx + m, cy + cell - m, 5, K.G1)
        end
    end end
    -- grid lines
    for i = 0, n do
        local t = (i % 5 == 0) and 5 or 2
        bb:paintRect(gx + i * cell - math.floor(t / 2), gy - 2, t, total + 4, K.BLACK)
        bb:paintRect(gx - 2, gy + i * cell - math.floor(t / 2), total + 4, t, K.BLACK)
    end
    self:hit(gx, gy, total, total, function(px, py)
        self:tapCell(math.floor(px / cell) + 1, math.floor(py / cell) + 1)
    end)
    self:bottomBar(bb, {
        { "Puzzles", function() self.view = "pick"; self:refresh("full") end },
        { "Clear", function()
            if not self.won then self:pushUndo() end
            for i = 1, #self.g do self.g[i] = 0 end
            self.won = false; self.solvedset[tostring(self.cur)] = nil
            self:save(); self:refresh("full") end },
        { "↶ Undo", function() self:undo() end },
        { "Exit", function() self:close() end },
    }, 110)
end

function NG:drawPick(bb)
    local done = 0
    for _ in pairs(self.solvedset) do done = done + 1 end
    self:header(bb, "NONOGRAM", "Choose a puzzle   (" .. done .. " of " .. #PUZZLES .. " solved)")
    local cols = 5
    local bw, bh, gap = 190, 112, 12
    local x0 = math.floor((self.W - (cols * bw + (cols - 1) * gap)) / 2)
    local y0 = 225
    for i, p in ipairs(PUZZLES) do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        local x, y = x0 + c * (bw + gap), y0 + r * (bh + gap)
        local solved = self.solvedset[tostring(i)]
        local started = self.saved[tostring(i)] and self.saved[tostring(i)]:find("[12]")
        if solved then bb:paintRect(x, y, bw, bh, K.G3) end
        bb:paintBorder(x, y, bw, bh, (i == self.cur) and 8 or 4, K.BLACK, 12, true)
        K.text(bb, tostring(i), x + bw / 2, y + 36, 46, { bold = true })
        K.text(bb, p.n .. "x" .. p.n, x + bw / 2, y + 82, 28)
        if solved then
            local cx, cy = x + bw - 34, y + 30
            K.line(bb, cx - 14, cy, cx - 4, cy + 12, 6); K.line(bb, cx - 4, cy + 12, cx + 16, cy - 14, 6)
        elseif started then
            bb:paintCircle(x + bw - 30, y + 30, 8, K.BLACK, 8)
        end
        self:hit(x, y, bw, bh, function() self.view = "play"; self:load(i); self:refresh("full") end)
    end
    local rows = math.ceil(#PUZZLES / cols)
    local ly = y0 + rows * (bh + gap) + 20
    K.text(bb, "check = solved      dot = in progress", self.W / 2, ly, 30)
    self:bottomBar(bb, {
        { "Random", function()
            local open = {}
            for i = 1, #PUZZLES do if not self.solvedset[tostring(i)] then open[#open + 1] = i end end
            if #open == 0 then for i = 1, #PUZZLES do open[i] = i end end
            self.view = "play"; self:load(open[math.random(#open)]); self:refresh("full") end },
        { "Back", function() if self.cur then self.view = "play"; self:refresh("full") end end },
        { "Exit", function() self:close() end },
    }, 110)
end

function NG:drawGame(bb)
    if self.view == "pick" then self:drawPick(bb) else self:drawPlay(bb) end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nonogram = function(on_close)
    math.randomseed(os.time())
    UIManager:show(NG:new{ on_close = on_close })
end
return WidgetContainer:extend{ name = "kt_nonogram", is_doc_only = false }
