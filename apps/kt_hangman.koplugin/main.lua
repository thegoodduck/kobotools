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
local WORDS_TEXT = "about above accept across action active actor admit adult after again agent agree ahead alarm album alert alive allow alone along always amount angle animal answer anyone appear apple arena argue arrive artist aside asleep attack author autumn avoid awake award aware badge baker balance ball banana banner barrel basket battery beach beauty because bedroom before behind believe below bench berry better beyond bicycle bike bird birthday biscuit black blanket blossom board bottle bottom bounce brain branch brave bread breakfast breeze bridge bright broken brother brush bubble bucket budget building butter button cabin cable camera candle canvas carpet carrot castle catch cattle ceiling center century chain chair chalk change channel chapter charge cheese cherry chicken child chimney circle circus citizen classic clean clever client climb clock close cloud clown coast coffee collar color comfort common compass concert connect cookie copper corner cotton couch country cousin cover crack craft crane crayon cream crowd crystal curtain cycle daisy damage dancer danger daughter dawn decide deep delay desert design dinner direct doctor dollar donkey double dragon drawer dream drink driver drum eagle early earth easel eight elbow electric elephant empty energy engine enjoy enough entire equal escape evening every exact example expert fabric factory fairy family farmer fashion feather fence fiddle field fifteen finger finish flame flavor flight floor flower flute foggy forest forget fork forward fountain freedom friend frozen fruit garden garlic gentle ghost giant ginger glass globe glove goose grain grape grass gravity green ground group guitar hammer hamper handle happy harbor harvest hazel health heart heavy helmet hidden hockey holiday honest honey horizon hospital hotel house humble hungry hunter hurry island jacket jelly jewel jigsaw journey jungle junior kettle kitchen kitten knife knight ladder lantern laugh lawyer leader leaf lemon lesson letter library light linen listen little lizard lobster lonely lucky lunch magic magnet mango maple marble market meadow melon memory mirror modern monkey moon morning mother mountain mouse muffin muscle museum music mystery napkin narrow nature needle nephew nickel night noble noodle north notice novel nurse ocean office olive onion orange orchard oyster paddle painter palace panda paper parade parent parrot pasta pastry peace peach pebble pencil penguin pepper picnic pillow pilot pirate planet plastic pocket poetry polar pond potato powder prairie pretty prince puzzle quartet queen quick quiet rabbit radio rainbow raisin ranch rapid raven reason recipe remote reward riddle river rocket rubber saddle safety sailor salad sandal school scissors season secret shadow shelf shiver shoulder silver simple singer sister sketch slipper smile snack snow soccer spider spoon spring square squirrel stable staple star station steam stone storm story street stripe summer sunny swing table teacher temple tennis thunder ticket tiger timber toast tomato tower tractor train travel treasure tulip tunnel turtle umbrella uncle valley velvet village violin visitor voyage wagon walnut wander warm water weather window winter wizard wonder yellow zebra zipper "
-- ===== Hangman =====
local WORDS = {}
for w in WORDS_TEXT:gmatch("%a+") do WORDS[#WORDS + 1] = w:upper() end
local MAXWRONG = 6

local HM = Game:extend{ name = "kt_hangman_screen" }

function HM:onInit()
    self.set = ktSettings("hangman")
    self.wins = self.set:readSetting("wins") or 0
    self.losses = self.set:readSetting("losses") or 0
    self.streak = self.set:readSetting("streak") or 0
    local w = self.set:readSetting("word")
    if type(w) == "string" and #w > 0 then
        self.word = w
        self.guessed = self.set:readSetting("guessed") or {}
    else
        self:reset(true)
    end
end

function HM:save()
    self.set:saveSetting("word", self.word); self.set:saveSetting("guessed", self.guessed)
    self.set:saveSetting("wins", self.wins); self.set:saveSetting("losses", self.losses)
    self.set:saveSetting("streak", self.streak)
    self.set:flush()
end

function HM:reset(nosave)
    local last = self.word
    local w
    repeat w = WORDS[math.random(#WORDS)] until w ~= last
    self.word = w
    self.guessed = {}
    if not nosave then self:save() end
end

function HM:wrongCount()
    local n = 0
    for l in pairs(self.guessed) do if not self.word:find(l, 1, true) then n = n + 1 end end
    return n
end

function HM:isWon()
    for ch in self.word:gmatch(".") do if not self.guessed[ch] then return false end end
    return true
end

function HM:state()
    if self:isWon() then return "won" end
    if self:wrongCount() >= MAXWRONG then return "lost" end
    return "play"
end

function HM:guess(l)
    if self:state() ~= "play" or self.guessed[l] then return end
    self.guessed[l] = true
    local st = self:state()
    if st == "won" then self.wins = self.wins + 1; self.streak = self.streak + 1
    elseif st == "lost" then self.losses = self.losses + 1; self.streak = 0 end
    self:save()
    self:refresh(st ~= "play" and "full" or "ui")
end

function HM:drawGallows(bb, x, y, w, h, wrong)
    local B = K.BLACK
    local t = 12
    local gx = x + 40
    -- base, pole, beam, brace, rope
    bb:paintRect(gx, y + h - t, 330, t, B)
    bb:paintRect(gx + 60, y, t, h, B)
    bb:paintRect(gx + 60, y, 240, t, B)
    K.line(bb, gx + 60, y + 90, gx + 150, y, 10, B)
    local rx = gx + 300 - 6
    bb:paintRect(rx - 3, y, 8, 60, B)
    local hx, hy = rx + 1, y + 60 + 50
    local th = 10
    if wrong >= 1 then bb:paintCircle(hx, hy, 50, B, th) end                  -- head
    if wrong >= 2 then bb:paintRect(hx - 5, hy + 50, th, 140, B) end   -- body
    local sy = hy + 75
    if wrong >= 3 then K.line(bb, hx, sy, hx - 80, sy + 70, th, B) end        -- left arm
    if wrong >= 4 then K.line(bb, hx, sy, hx + 80, sy + 70, th, B) end        -- right arm
    local ly = hy + 190
    if wrong >= 5 then K.line(bb, hx, ly, hx - 70, ly + 85, th, B) end       -- left leg
    if wrong >= 6 then K.line(bb, hx, ly, hx + 70, ly + 85, th, B) end       -- right leg
    if wrong >= 6 then
        -- dead eyes
        K.line(bb, hx - 24, hy - 14, hx - 8, hy + 2, 5, B); K.line(bb, hx - 8, hy - 14, hx - 24, hy + 2, 5, B)
        K.line(bb, hx + 8, hy - 14, hx + 24, hy + 2, 5, B); K.line(bb, hx + 24, hy - 14, hx + 8, hy + 2, 5, B)
    end
end

function HM:drawGame(bb)
    local st = self:state()
    local wrong = self:wrongCount()
    local status
    if st == "won" then status = "You got it!  Streak: " .. self.streak
    elseif st == "lost" then status = "Out of lives - the word was " .. self.word
    else status = "Wrong guesses: " .. wrong .. " / " .. MAXWRONG .. "   (" .. (MAXWRONG - wrong) .. " left)" end
    self:header(bb, "Hangman", status)
    self:drawGallows(bb, 90, 240, 500, 400, wrong)
    -- score box on the right
    K.text(bb, "Won", 860, 300, 34, { bold = true })
    K.text(bb, tostring(self.wins), 860, 360, 60, { bold = true })
    K.text(bb, "Lost", 860, 470, 34, { bold = true })
    K.text(bb, tostring(self.losses), 860, 530, 60, { bold = true })
    -- word
    local n = #self.word
    local cw = math.min(100, math.floor((self.W - 80) / n))
    local x0 = math.floor((self.W - cw * n) / 2)
    local wy = 725
    local i = 0
    for ch in self.word:gmatch(".") do
        local cx = x0 + i * cw + (cw / 2)
        local show = self.guessed[ch] or st == "lost"
        if show then
            local missed = (st == "lost" and not self.guessed[ch])
            K.text(bb, ch, cx, wy - 8, 72, { bold = true, color = missed and K.G1 or K.BLACK })
        end
        bb:paintRect(x0 + i * cw + 10, wy + 40, cw - 20, 6, K.BLACK)
        i = i + 1
    end
    -- letter grid
    local cols = 7
    local cellw, cellh = 140, 100
    local gx = math.floor((self.W - cols * cellw) / 2)
    local gy = 800
    for k = 0, 25 do
        local l = string.char(65 + k)
        local row, col = math.floor(k / cols), k % cols
        local rowcount = (row == 3) and (26 - 21) or cols
        local rx = gx + col * cellw
        if row == 3 then rx = math.floor((self.W - rowcount * cellw) / 2) + col * cellw end
        local y = gy + row * (cellh + 8)
        local used = self.guessed[l]
        local hit = used and self.word:find(l, 1, true)
        if used then
            bb:paintRect(rx + 8, y, cellw - 16, cellh, hit and K.G2 or K.G3)
            bb:paintBorder(rx + 8, y, cellw - 16, cellh, 3, K.BLACK, 10, true)
            K.text(bb, l, rx + cellw / 2, y + cellh / 2, 52, { bold = true, color = hit and K.WHITE or K.G2 })
            if not hit then K.line(bb, rx + 30, y + 22, rx + cellw - 30, y + cellh - 22, 4, K.G2) end
        else
            self:button(bb, rx + 8, y, cellw - 16, cellh, l, st == "play" and function() self:guess(l) end or nil, { px = 52 })
        end
    end
    self:bottomBar(bb, {
        { "New Game", function() self:reset(); self:refresh("full") end },
        { "Exit", function() self:close() end },
    }, 110)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hangman = function(on_close)
    math.randomseed(os.time())
    UIManager:show(HM:new{ on_close = on_close })
end
return WidgetContainer:extend{ name = "kt_hangman", is_doc_only = false }
