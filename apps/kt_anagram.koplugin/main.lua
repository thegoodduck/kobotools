-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

-- font sizes in real pixels (KOReader scales font sizes by DPI)
function K.fs(px)
    return px / (Screen:scaleBySize(100) / 100)
end

-- cached centered text drawing
local tcache = {}
function K.text(text, px, white, bold)
    local key = text .. "|" .. px .. "|" .. (white and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = tcache[key]
    if not tw then
        tw = TextWidget:new{
            text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
            fgcolor = white and WHITE or BLACK,
        }
        tcache[key] = tw
    end
    return tw
end

function K.drawText(bb, text, px, x, y, w, h, white, bold)
    local tw = K.text(text, px, white, bold)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

-- thick line made from stamped squares
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local half = math.floor(t / 2)
    for i = 0, n, 2 do
        bb:paintRect(math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color)
    end
end

-- persistent settings (nil-safe)
function K.settings(app)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local LuaSettings = require("luasettings")
        return LuaSettings:open(KT.dataDir(app) .. "/state.lua")
    end)
    if ok then return res end
    return nil
end

-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        paint(self, bb, x, y)
    end
    function b:onTapBoard(_, ges)
        if on_tap then on_tap(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then on_hold(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

-- status line
function K.status(w, h, px)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px)), bold = true, max_width = w - 40 }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return {
        widget = cc,
        set = function(text) tw:setText(text) end,
    }
end

-- row of equally wide buttons. specs: { {text=, callback=, [invert=bool]}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = Blitbuffer.ColorRGB32(255, 224, 224, 0xFF),
            callback = sp.callback,
        }
        if sp.invert then btn.frame.invert = true end
        btns[i] = btn
        hg[#hg + 1] = btn
        if i < n then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    hg.buttons = btns
    return hg
end

function K.setBtn(btn, text, invert)
    btn:setText(text, btn.width)
    btn.frame.invert = invert and true or false
end

-- Build the full-screen app. o = { title, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction) }
-- layout constants are exposed via K.layout(nrows)
function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(100 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(112 * u)
    L.gap = math.floor(16 * u)
    L.side = math.floor(36 * u)
    L.bottom = math.floor(24 * u)
    local avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, avail)
    return L
end

function K.root(L, o)
    local vg = VerticalGroup:new{ align = "center" }
    -- coloured title band (Kaleido colour screen)
    vg[#vg + 1] = FrameContainer:new{
        background = Blitbuffer.ColorRGB32(208, 32, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
        width = L.W, height = L.header,
        CenterContainer:new{
            dimen = Geom:new{ w = L.W, h = L.header },
            TextWidget:new{ text = o.title, face = Font:getFace("cfont", K.fs(62)), bold = true, fgcolor = Blitbuffer.COLOR_WHITE },
        },
    }
    vg[#vg + 1] = o.status.widget
    vg[#vg + 1] = o.board
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    local root = InputContainer:new{
        name = "kt_game", kt_header = L.header,
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{
            background = WHITE, bordersize = 0, padding = 0, margin = 0,
            width = L.W, height = L.H,
            vg,
        },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = {
            KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } },
        }
        function root:onKTSwipe(_, ges)
            o.on_swipe(ges.direction)
            return true
        end
    end
    local count = 0
    -- refresh the whole app; every 12th call (or force_full) does a flashing full refresh
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui")
        end
    end
    return root
end
-- ===== end kit =====

-- ===== Anagram =====
-- Six- and seven-letter words; the list is filtered to those lengths at load time.
local WORDS_TXT = [==[
planet
orange
guitar
rocket
garden
window
bottle
castle
dinner
forest
hammer
jacket
kitten
ladder
marble
needle
pencil
rabbit
silver
tunnel
valley
winter
yellow
anchor
barrel
branch
bridge
butter
canyon
carpet
cherry
coffee
cotton
desert
dragon
engine
falcon
flower
glider
goblin
hunter
island
jungle
legend
lizard
magnet
meadow
mirror
muscle
nature
pirate
pocket
poetry
portal
rescue
ribbon
saddle
sailor
shadow
silent
spider
spirit
sunset
temple
tomato
travel
turtle
violin
wallet
wizard
pebble
candle
basket
bishop
cactus
camera
pickle
puzzle
ticket
fabric
honest
humble
insect
jewels
kernel
launch
lesson
likely
market
member
mental
minute
monkey
museum
napkin
office
orchid
parent
pepper
pillow
potato
praise
puddle
random
record
reason
bronze
buffet
danger
detail
diesel
editor
effort
expert
family
farmer
fiddle
finger
fossil
gadget
gentle
golden
hungry
insult
jigsaw
kidney
leader
mantle
medium
mosaic
nickel
noodle
oyster
packet
parrot
pastry
patrol
plaster
prairie
public
puppet
reptile
rubber
safari
salmon
scooter
seaman
shovel
signal
simple
sketch
slogan
smooth
soccer
sponge
square
stable
statue
summer
switch
symbol
target
temper
tender
thirst
throne
timber
tissue
tongue
tumble
tuxedo
unique
violet
walnut
weapon
wealth
wonder
wrench
yogurt
zipper
balloon
blanket
cabinet
captain
chicken
dolphin
fortune
general
harvest
horizon
journal
kitchen
lobster
machine
nothing
orchard
penguin
phoenix
plastic
present
printer
pumpkin
rainbow
respect
shelter
sandbox
scratch
soldier
spinach
student
sunrise
teacher
thunder
tornado
trumpet
unicorn
vitamin
whisper
workout
writing
balance
compass
crystal
diamond
eclipse
freedom
gravity
hostage
illness
jasmine
kingdom
lantern
leopard
monster
neutron
pioneer
quarter
seminar
traffic
uniform
vacancy
village
volcano
zealous
chapter
cupcake
dynamic
elegant
fantasy
garnish
harmony
insight
journey
justice
lineage
mineral
octopus
outpost
pattern
perfume
plumber
popcorn
puzzled
scholar
seafood
sheriff
slipper
snowman
spanner
statute
stunned
surplus
tangent
thimble
tinsel
trapeze
trilogy
trinket
twister
vampire
venture
wayward
weekend
welfare
whistle
wildcat
wrinkle
bamboo
bakery
beaver
biscuit
blossom
cabbage
chisel
cinema
circle
cobweb
cookie
copper
cradle
credit
crayon
cricket
dagger
damage
dessert
domain
donkey
double
drawer
eleven
emerald
empire
errand
feather
fellow
forget
fungus
glacier
goblet
hamster
harbor
hatred
helmet
hermit
icicle
kettle
mammal
marker
meteor
orphan
paddle
parade
pillar
plunge
poster
pottery
pulley
quartz
ransom
remote
script
seaweed
sermon
shrimp
silken
snorkel
soprano
sorrow
sparrow
stripe
sultan
summit
sunday
tablet
tavern
throat
toddler
toffee
tractor
trophy
turkey
twelve
utmost
vanish
velvet
volume
walrus
whiskey
winner
zodiac
]==]

local WORDS = {}
for w in WORDS_TXT:gmatch("%a+") do
    if #w == 6 or #w == 7 then WORDS[#WORDS + 1] = w end
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

local function center(bb, tw, x, y, w, h)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.anagram = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("anagram")
    local S = { score = 0, streak = 0, best = 0 }
    if st then
        pcall(function()
            local a, b, c = st:readSetting("score"), st:readSetting("streak"), st:readSetting("best")
            if type(a) == "number" then S.score = a end
            if type(b) == "number" then S.streak = b end
            if type(c) == "number" then S.best = c end
        end)
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("score", S.score)
            st:saveSetting("streak", S.streak)
            st:saveSetting("best", S.best)
            st:flush()
        end)
    end

    local L = K.layout(2)
    local W, side = L.W, L.side
    local gap = math.floor(12 * L.u)
    local T = math.min(math.floor((W - 2 * side - 6 * gap) / 7), math.floor(150 * L.u))
    local bh = L.H - L.header - L.status - L.gap - 2 * (L.btn + L.gap) - L.bottom
    local ANS_Y = math.floor(40 * L.u)
    local MSG_Y = ANS_Y + T + math.floor(70 * L.u)
    local TRAY_Y = bh - T - math.floor(90 * L.u)

    -- word deck: every word once, reshuffled when exhausted
    local deck = {}
    local function nextWord()
        if #deck == 0 then
            for i = 1, #WORDS do deck[i] = i end
            shuffle(deck)
        end
        return WORDS[table.remove(deck)]
    end

    local R
    local root
    local status = K.status(W, L.status, 34)
    local function refreshAll()
        status.set(string.format("Score %d   Streak %d   Best streak %d", S.score, S.streak, S.best))
        root:refresh()
    end

    local function slotX(i, n)
        local total = n * T + (n - 1) * gap
        return math.floor((W - total) / 2) + (i - 1) * (T + gap)
    end

    local function answerStr()
        local s = {}
        for k, idx in ipairs(R.answer) do s[k] = R.letters[idx] end
        return table.concat(s)
    end

    local function newRound(msg)
        local t = nextWord()
        local n = #t
        local letters = {}
        for i = 1, n do letters[i] = t:sub(i, i) end
        local order = {}
        for i = 1, n do order[i] = i end
        for _ = 1, 30 do
            shuffle(order)
            local s = {}
            for i = 1, n do s[i] = letters[order[i]] end
            if table.concat(s) ~= t then break end
        end
        R = { target = t, n = n, letters = letters, order = order, answer = {}, hints = 0,
            msg = msg or "Tap the letters to spell the word" }
    end

    local function solved()
        local pts = (R.hints == 0) and 10 or 5
        S.score = S.score + pts
        S.streak = S.streak + 1
        if S.streak > S.best then S.best = S.streak end
        save()
        newRound(string.format("Correct: %s  +%d", R.target:upper(), pts))
    end

    local function checkFull()
        if #R.answer < R.n then return end
        if answerStr() == R.target then
            solved()
        else
            R.msg = "Not quite - tap an answer tile to undo it"
        end
    end

    local function fromTray(p)
        local idx = table.remove(R.order, p)
        R.answer[#R.answer + 1] = idx
        checkFull()
    end

    local function fromAnswer(k)
        local idx = table.remove(R.answer, k)
        R.order[#R.order + 1] = idx
    end

    local function clearAnswer()
        while #R.answer > 0 do table.insert(R.order, table.remove(R.answer)) end
    end

    local function hint()
        -- give back anything wrong from the first mismatch on, then place the next correct letter
        local k = 1
        while k <= #R.answer and R.letters[R.answer[k]] == R.target:sub(k, k) do k = k + 1 end
        while #R.answer >= k do table.insert(R.order, table.remove(R.answer)) end
        local want = R.target:sub(#R.answer + 1, #R.answer + 1)
        for p, idx in ipairs(R.order) do
            if R.letters[idx] == want then
                table.remove(R.order, p)
                R.answer[#R.answer + 1] = idx
                break
            end
        end
        R.hints = R.hints + 1
        R.msg = string.format("Hint: letter %d is %s", #R.answer, want:upper())
        checkFull()
    end

    local function skip()
        S.streak = 0
        save()
        newRound("The word was " .. R.target:upper())
    end

    local letterTW = {}
    local function letter(ch, white)
        local key = ch .. (white and "w" or "b")
        local tw = letterTW[key]
        if not tw then
            tw = TextWidget:new{ text = ch:upper(), face = Font:getFace("cfont", K.fs(96)), bold = true,
                fgcolor = white and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK }
            letterTW[key] = tw
        end
        return tw
    end
    local msgTW = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(38)), max_width = W - 2 * side }

    local function paint(self, bb, x, y)
        local n = R.n
        for k = 1, n do
            local sx = x + slotX(k, n)
            local idx = R.answer[k]
            if idx then
                bb:paintRect(sx, y + ANS_Y, T, T, Blitbuffer.COLOR_WHITE)
                bb:paintBorder(sx, y + ANS_Y, T, T, 5, Blitbuffer.COLOR_BLACK)
                center(bb, letter(R.letters[idx], false), sx, y + ANS_Y, T, T)
            else
                bb:paintBorder(sx, y + ANS_Y, T, T, 3, Blitbuffer.COLOR_GRAY_9)
            end
        end
        msgTW:setText(R.msg)
        center(bb, msgTW, x, y + MSG_Y, W, math.floor(80 * L.u))
        for p, idx in ipairs(R.order) do
            local sx = x + slotX(p, n)
            local KK = package.loaded["ktkit"]
            if KK then KK.rrect(bb, sx, y + TRAY_Y, T, T, KK.SEQ[(p - 1) % 6 + 1], 10) else bb:paintRect(sx, y + TRAY_Y, T, T, Blitbuffer.COLOR_BLACK) end
            center(bb, letter(R.letters[idx], true), sx, y + TRAY_Y, T, T)
        end
    end

    local board = K.board(W, bh, paint, function(_, bx, by)
        if not R then return end
        if by >= ANS_Y and by < ANS_Y + T then
            for k = 1, #R.answer do
                local sx = slotX(k, R.n)
                if bx >= sx and bx < sx + T then
                    fromAnswer(k)
                    refreshAll()
                    return
                end
            end
        elseif by >= TRAY_Y and by < TRAY_Y + T then
            for p = 1, #R.order do
                local sx = slotX(p, R.n)
                if bx >= sx and bx < sx + T then
                    fromTray(p)
                    refreshAll()
                    return
                end
            end
        end
    end)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = side }, r }
    end

    newRound()
    root = K.root(L, {
        title = "Anagram", status = status, board = board,
        rows = {
            indent(K.row({
                { text = "Shuffle", callback = function() shuffle(R.order); refreshAll() end },
                { text = "Clear", callback = function() clearAnswer(); refreshAll() end },
                { text = "Hint", callback = function() hint(); refreshAll() end },
                { text = "Skip", callback = function() skip(); refreshAll() end },
            }, W - 2 * side, L.btn, L.gap, 34)),
            indent(K.row({ { text = "Exit", callback = function() root:exit() end } },
                W - 2 * side, L.btn, L.gap, 36)),
        },
        on_close = on_close,
    })
    refreshAll()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_anagram", is_doc_only = false }
