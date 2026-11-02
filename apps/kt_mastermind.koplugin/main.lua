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
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(224, 112, 0, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(255, 235, 208, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(224, 112, 0, 0xFF))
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
-- ===== Mastermind =====
local NPEG, NSYM, MAXG = 4, 6, 10
local LETTERS = { "A", "B", "C", "D", "E", "F" }

-- draw symbol s (1..6) centred at cx,cy radius r
local function drawSym(bb, s, cx, cy, r)
    cx, cy = math.floor(cx), math.floor(cy)
    local BL, WH = K.BLACK, K.WHITE
    local KK = package.loaded["ktkit"]
    if KK then
        -- colour pegs (shape + letter kept for black/white readability)
        local col = ({ KK.C.red, KK.C.blue, KK.C.green, KK.C.yellow, KK.C.purple, KK.C.orange })[s]
        KK.circle(bb, cx, cy, r + 4, BL)
        KK.circle(bb, cx, cy, r, col)
        local KT = KK.text(LETTERS[s], math.floor(r * 1.0), s == 4 and BL or WH, true)
        local ts = KT:getSize()
        KT:paintTo(bb, cx - math.floor(ts.w / 2), cy - math.floor(ts.h / 2))
        return
    end
    local tcol = WH
    if s == 1 then bb:paintCircle(cx, cy, r, BL, r)
    elseif s == 2 then bb:paintRect(cx - r, cy - r, 2 * r, 2 * r, BL)
    elseif s == 3 then K.triangle(bb, cx, cy - 2, r + 4, BL)
    elseif s == 4 then K.diamond(bb, cx, cy, r + 6, BL)
    elseif s == 5 then
        bb:paintCircle(cx, cy, r, BL, r); bb:paintCircle(cx, cy, r - 7, WH, r - 7); tcol = BL
    else
        bb:paintRect(cx - r, cy - r, 2 * r, 2 * r, BL); bb:paintRect(cx - r + 7, cy - r + 7, 2 * r - 14, 2 * r - 14, WH); tcol = BL
    end
    local dy = (s == 3) and 8 or 0
    K.text(bb, LETTERS[s], cx, cy + dy, math.floor(r * 1.0), { bold = true, color = tcol })
end

local function score(secret, guess)
    local black, sc, gc = 0, {}, {}
    for i = 1, NSYM do sc[i] = 0; gc[i] = 0 end
    for i = 1, NPEG do
        if secret[i] == guess[i] then black = black + 1
        else sc[secret[i]] = sc[secret[i]] + 1; gc[guess[i]] = gc[guess[i]] + 1 end
    end
    local white = 0
    for i = 1, NSYM do white = white + math.min(sc[i], gc[i]) end
    return black, white
end

local MM = Game:extend{ name = "kt_mastermind_screen" }

function MM:onInit()
    self.set = ktSettings("mastermind")
    self.best = self.set:readSetting("best")
    self.wins = self.set:readSetting("wins") or 0
    self.played = self.set:readSetting("played") or 0
    local s = self.set:readSetting("secret")
    if type(s) == "table" and #s == NPEG then
        self.secret = s
        self.guesses = self.set:readSetting("guesses") or {}
        self.cur = self.set:readSetting("cur") or {}
        self.state = self.set:readSetting("state") or "play"
    else
        self:reset(true)
    end
end

function MM:save()
    self.set:saveSetting("secret", self.secret); self.set:saveSetting("guesses", self.guesses)
    self.set:saveSetting("cur", self.cur); self.set:saveSetting("state", self.state)
    self.set:saveSetting("best", self.best); self.set:saveSetting("wins", self.wins)
    self.set:saveSetting("played", self.played)
    self.set:flush()
end

function MM:reset(nosave)
    self.secret = {}
    for i = 1, NPEG do self.secret[i] = math.random(NSYM) end
    self.guesses, self.cur, self.state = {}, {}, "play"
    if not nosave then self:save() end
end

function MM:filled()
    for i = 1, NPEG do if not self.cur[i] then return false end end
    return true
end

function MM:addSym(s)
    if self.state ~= "play" then return end
    for i = 1, NPEG do
        if not self.cur[i] then self.cur[i] = s; break end
    end
    self:save(); self:refresh()
end

function MM:submit()
    if self.state ~= "play" or not self:filled() then return end
    local g = {}
    for i = 1, NPEG do g[i] = self.cur[i] end
    local b, w = score(self.secret, g)
    self.guesses[#self.guesses + 1] = { g = g, b = b, w = w }
    self.cur = {}
    if b == NPEG then
        self.state = "won"; self.wins = self.wins + 1; self.played = self.played + 1
        local n = #self.guesses
        if not self.best or n < self.best then self.best = n end
    elseif #self.guesses >= MAXG then
        self.state = "lost"; self.played = self.played + 1
    end
    self:save()
    self:refresh(self.state ~= "play" and "full" or ((#self.guesses % 5 == 0) and "full" or "ui"))
end

function MM:drawFeedback(bb, cx, cy, b, w)
    local k = 0
    for i = 1, NPEG do
        local px = cx + ((i - 1) % 2 == 0 and -27 or 27)
        local py = cy + (i <= 2 and -22 or 22)
        if i <= b then bb:paintCircle(px, py, 18, K.BLACK, 18)
        elseif i <= b + w then
            bb:paintCircle(px, py, 18, K.BLACK, 18); bb:paintCircle(px, py, 12, K.WHITE, 12)
        else bb:paintCircle(px, py, 4, K.G2, 4) end
    end
end

function MM:drawGame(bb)
    local status
    if self.state == "won" then
        status = "Cracked it in " .. #self.guesses .. (#self.guesses == 1 and " guess!" or " guesses!")
        if self.best then status = status .. "  Best: " .. self.best end
    elseif self.state == "lost" then status = "Out of guesses. The code is shown above."
    else status = "Guess " .. (#self.guesses + 1) .. " of " .. MAXG end
    self:header(bb, "MASTERMIND", status)
    -- legend
    local ly = 214
    bb:paintCircle(150, ly, 12, K.BLACK, 12)
    K.text(bb, "right symbol, right place", 175, ly, 28, { align = "l" })
    bb:paintCircle(600, ly, 12, K.BLACK, 12); bb:paintCircle(600, ly, 8, K.WHITE, 8)
    K.text(bb, "right symbol, wrong place", 625, ly, 28, { align = "l" })

    local top, rh = 245, 82
    local sx0, sdx, fbx = 190, 170, 860
    -- secret row
    local sy = top + rh / 2
    local show = self.state ~= "play"
    bb:paintRect(60, top + rh - 2, self.W - 120, 4, K.BLACK)
    K.text(bb, "Code", 100, sy, 28, { bold = true })
    for i = 1, NPEG do
        local cx = sx0 + (i - 1) * sdx
        if show then drawSym(bb, self.secret[i], cx, sy, 32)
        else
            bb:paintCircle(cx, sy, 32, K.G2, 32); K.text(bb, "?", cx, sy, 40, { bold = true, color = K.WHITE })
        end
    end
    -- guess rows
    for r = 1, MAXG do
        local y = top + r * rh
        local cy = y + rh / 2
        if r == #self.guesses + 1 and self.state == "play" then
            bb:paintRect(60, y + 2, self.W - 120, rh - 4, K.G3)
            bb:paintRect(60, y + 2, 8, rh - 4, K.BLACK)
        end
        bb:paintRect(60, y + rh - 1, self.W - 120, 2, K.G2)
        K.text(bb, tostring(r), 100, cy, 34, { bold = true })
        local gr = self.guesses[r]
        for i = 1, NPEG do
            local cx = sx0 + (i - 1) * sdx
            if gr then drawSym(bb, gr.g[i], cx, cy, 32)
            elseif r == #self.guesses + 1 and self.state == "play" then
                if self.cur[i] then
                    drawSym(bb, self.cur[i], cx, cy, 32)
                    self:hit(cx - 60, y, 120, rh, function() self.cur[i] = nil; self:save(); self:refresh() end)
                else
                    bb:paintBorder(cx - 32, cy - 32, 64, 64, 3, K.BLACK, 32, true)
                end
            else
                bb:paintCircle(cx, cy, 6, K.G2, 6)
            end
        end
        if gr then self:drawFeedback(bb, fbx, cy, gr.b, gr.w) end
    end
    -- palette
    local py = top + (MAXG + 1) * rh + 25
    local pw = math.floor((self.W - 80) / NSYM)
    for s = 1, NSYM do
        local x = 40 + (s - 1) * pw
        bb:paintBorder(x + 6, py, pw - 12, 110, 3, K.BLACK, 10, true)
        drawSym(bb, s, x + pw / 2, py + 55, 32)
        self:hit(x, py, pw, 110, function() self:addSym(s) end)
    end
    -- bar
    local ok = self.state == "play" and self:filled()
    self:bottomBar(bb, {
        { "New Game", function() self:reset(); self:refresh("full") end },
        { "Undo", function()
            if self.state ~= "play" then return end
            for i = NPEG, 1, -1 do if self.cur[i] then self.cur[i] = nil; break end end
            self:save(); self:refresh() end },
        { ok and "SUBMIT" or "Submit", function() self:submit() end, ok },
        { "Exit", function() self:close() end },
    }, 110)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mastermind = function(on_close)
    math.randomseed(os.time())
    UIManager:show(MM:new{ on_close = on_close })
end
return WidgetContainer:extend{ name = "kt_mastermind", is_doc_only = false }
