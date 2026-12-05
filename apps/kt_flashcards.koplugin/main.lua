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
            background = Blitbuffer.ColorRGB32(242, 230, 216, 0xFF),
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
        background = Blitbuffer.ColorRGB32(139, 80, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Flashcards (Leitner boxes) =====
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local NBOX = 5

-- from / to: labels shown above the front and back of each card
local DECKS = {
    {
        key = "capitals", name = "World capitals", from = "Country", to = "Capital",
        cards = {
            { "France", "Paris" }, { "Germany", "Berlin" }, { "Italy", "Rome" }, { "Spain", "Madrid" },
            { "Portugal", "Lisbon" }, { "United Kingdom", "London" }, { "Ireland", "Dublin" },
            { "Netherlands", "Amsterdam" }, { "Belgium", "Brussels" }, { "Switzerland", "Bern" },
            { "Austria", "Vienna" }, { "Poland", "Warsaw" }, { "Czechia", "Prague" }, { "Hungary", "Budapest" },
            { "Romania", "Bucharest" }, { "Bulgaria", "Sofia" }, { "Greece", "Athens" }, { "Turkey", "Ankara" },
            { "Norway", "Oslo" }, { "Sweden", "Stockholm" }, { "Finland", "Helsinki" }, { "Denmark", "Copenhagen" },
            { "Iceland", "Reykjavik" }, { "Russia", "Moscow" }, { "Ukraine", "Kyiv" }, { "Belarus", "Minsk" },
            { "Estonia", "Tallinn" }, { "Latvia", "Riga" }, { "Lithuania", "Vilnius" }, { "Croatia", "Zagreb" },
            { "Serbia", "Belgrade" }, { "Slovenia", "Ljubljana" }, { "Slovakia", "Bratislava" }, { "Albania", "Tirana" },
            { "Egypt", "Cairo" }, { "Morocco", "Rabat" }, { "Algeria", "Algiers" }, { "Tunisia", "Tunis" },
            { "Libya", "Tripoli" }, { "Kenya", "Nairobi" }, { "Ethiopia", "Addis Ababa" }, { "Nigeria", "Abuja" },
            { "Ghana", "Accra" }, { "Senegal", "Dakar" }, { "Angola", "Luanda" }, { "Tanzania", "Dodoma" },
            { "Uganda", "Kampala" }, { "Zambia", "Lusaka" }, { "Zimbabwe", "Harare" }, { "Namibia", "Windhoek" },
            { "Canada", "Ottawa" }, { "United States", "Washington, D.C." }, { "Mexico", "Mexico City" },
            { "Cuba", "Havana" }, { "Jamaica", "Kingston" }, { "Peru", "Lima" }, { "Chile", "Santiago" },
            { "Argentina", "Buenos Aires" }, { "Brazil", "Brasilia" }, { "Colombia", "Bogota" },
            { "Venezuela", "Caracas" }, { "Ecuador", "Quito" }, { "Uruguay", "Montevideo" }, { "Paraguay", "Asuncion" },
            { "Japan", "Tokyo" }, { "China", "Beijing" }, { "South Korea", "Seoul" }, { "North Korea", "Pyongyang" },
            { "Mongolia", "Ulaanbaatar" }, { "India", "New Delhi" }, { "Pakistan", "Islamabad" },
            { "Afghanistan", "Kabul" }, { "Iran", "Tehran" }, { "Iraq", "Baghdad" }, { "Saudi Arabia", "Riyadh" },
            { "Jordan", "Amman" }, { "Thailand", "Bangkok" }, { "Vietnam", "Hanoi" }, { "Cambodia", "Phnom Penh" },
            { "Indonesia", "Jakarta" }, { "Philippines", "Manila" }, { "Malaysia", "Kuala Lumpur" },
            { "Australia", "Canberra" }, { "New Zealand", "Wellington" }, { "Nepal", "Kathmandu" },
            { "Sri Lanka", "Colombo" }, { "Bangladesh", "Dhaka" },
        },
    },
    {
        key = "french", name = "French basics", from = "French", to = "English",
        cards = {
            { "bonjour", "hello" }, { "au revoir", "goodbye" }, { "merci", "thank you" },
            { "s'il vous plaît", "please" }, { "oui", "yes" }, { "non", "no" }, { "pardon", "sorry" },
            { "chat", "cat" }, { "chien", "dog" }, { "maison", "house" }, { "livre", "book" },
            { "eau", "water" }, { "pain", "bread" }, { "fromage", "cheese" }, { "pomme", "apple" },
            { "vin", "wine" }, { "café", "coffee" }, { "thé", "tea" }, { "lait", "milk" }, { "oeuf", "egg" },
            { "poisson", "fish" }, { "viande", "meat" }, { "légume", "vegetable" }, { "fruit", "fruit" },
            { "rouge", "red" }, { "bleu", "blue" }, { "vert", "green" }, { "jaune", "yellow" },
            { "noir", "black" }, { "blanc", "white" }, { "un", "one" }, { "deux", "two" }, { "trois", "three" },
            { "quatre", "four" }, { "cinq", "five" }, { "six", "six" }, { "sept", "seven" }, { "huit", "eight" },
            { "neuf", "nine" }, { "dix", "ten" }, { "lundi", "Monday" }, { "mardi", "Tuesday" },
            { "mercredi", "Wednesday" }, { "jeudi", "Thursday" }, { "vendredi", "Friday" },
            { "samedi", "Saturday" }, { "dimanche", "Sunday" }, { "matin", "morning" }, { "soir", "evening" },
            { "nuit", "night" }, { "jour", "day" }, { "aujourd'hui", "today" }, { "demain", "tomorrow" },
            { "hier", "yesterday" }, { "grand", "big" }, { "petit", "small" }, { "chaud", "hot" },
            { "froid", "cold" }, { "ami", "friend" }, { "famille", "family" }, { "mère", "mother" },
            { "père", "father" }, { "école", "school" }, { "ville", "city" }, { "rue", "street" },
            { "gare", "station" }, { "train", "train" }, { "voiture", "car" }, { "porte", "door" },
            { "fenêtre", "window" }, { "table", "table" }, { "chaise", "chair" },
        },
    },
    {
        key = "russian", name = "Russian basics", from = "Russian", to = "English",
        cards = {
            { "Привет", "hello" }, { "Пока", "bye" }, { "Спасибо", "thank you" }, { "Пожалуйста", "please" },
            { "Да", "yes" }, { "Нет", "no" }, { "Извините", "sorry" }, { "Кошка", "cat" }, { "Собака", "dog" },
            { "Дом", "house" }, { "Книга", "book" }, { "Вода", "water" }, { "Хлеб", "bread" }, { "Сыр", "cheese" },
            { "Яблоко", "apple" }, { "Вино", "wine" }, { "Кофе", "coffee" }, { "Чай", "tea" }, { "Молоко", "milk" },
            { "Яйцо", "egg" }, { "Рыба", "fish" }, { "Мясо", "meat" }, { "Красный", "red" }, { "Синий", "blue" },
            { "Зелёный", "green" }, { "Жёлтый", "yellow" }, { "Чёрный", "black" }, { "Белый", "white" },
            { "Один", "one" }, { "Два", "two" }, { "Три", "three" }, { "Четыре", "four" }, { "Пять", "five" },
            { "Шесть", "six" }, { "Семь", "seven" }, { "Восемь", "eight" }, { "Девять", "nine" },
            { "Десять", "ten" }, { "Понедельник", "Monday" }, { "Вторник", "Tuesday" }, { "Среда", "Wednesday" },
            { "Четверг", "Thursday" }, { "Пятница", "Friday" }, { "Суббота", "Saturday" },
            { "Воскресенье", "Sunday" }, { "Утро", "morning" }, { "Вечер", "evening" }, { "Ночь", "night" },
            { "День", "day" }, { "Сегодня", "today" }, { "Завтра", "tomorrow" }, { "Вчера", "yesterday" },
            { "Большой", "big" }, { "Маленький", "small" }, { "Горячий", "hot" }, { "Холодный", "cold" },
            { "Друг", "friend" }, { "Семья", "family" }, { "Мать", "mother" }, { "Отец", "father" },
            { "Школа", "school" }, { "Город", "city" }, { "Улица", "street" }, { "Машина", "car" },
            { "Дверь", "door" }, { "Окно", "window" }, { "Стол", "table" }, { "Стул", "chair" },
        },
    },
    {
        key = "elements", name = "Periodic elements", from = "Symbol", to = "Element",
        cards = {
            { "H", "Hydrogen (1)" }, { "He", "Helium (2)" }, { "Li", "Lithium (3)" }, { "Be", "Beryllium (4)" },
            { "B", "Boron (5)" }, { "C", "Carbon (6)" }, { "N", "Nitrogen (7)" }, { "O", "Oxygen (8)" },
            { "F", "Fluorine (9)" }, { "Ne", "Neon (10)" }, { "Na", "Sodium (11)" }, { "Mg", "Magnesium (12)" },
            { "Al", "Aluminium (13)" }, { "Si", "Silicon (14)" }, { "P", "Phosphorus (15)" }, { "S", "Sulfur (16)" },
            { "Cl", "Chlorine (17)" }, { "Ar", "Argon (18)" }, { "K", "Potassium (19)" }, { "Ca", "Calcium (20)" },
            { "Sc", "Scandium (21)" }, { "Ti", "Titanium (22)" }, { "V", "Vanadium (23)" }, { "Cr", "Chromium (24)" },
            { "Mn", "Manganese (25)" }, { "Fe", "Iron (26)" }, { "Co", "Cobalt (27)" }, { "Ni", "Nickel (28)" },
            { "Cu", "Copper (29)" }, { "Zn", "Zinc (30)" }, { "Ga", "Gallium (31)" }, { "Ge", "Germanium (32)" },
            { "As", "Arsenic (33)" }, { "Se", "Selenium (34)" }, { "Br", "Bromine (35)" }, { "Kr", "Krypton (36)" },
            { "Rb", "Rubidium (37)" }, { "Sr", "Strontium (38)" }, { "Y", "Yttrium (39)" }, { "Zr", "Zirconium (40)" },
            { "Nb", "Niobium (41)" }, { "Mo", "Molybdenum (42)" }, { "Ag", "Silver (47)" }, { "Cd", "Cadmium (48)" },
            { "Sn", "Tin (50)" }, { "Sb", "Antimony (51)" }, { "I", "Iodine (53)" }, { "Xe", "Xenon (54)" },
            { "Cs", "Caesium (55)" }, { "Ba", "Barium (56)" }, { "W", "Tungsten (74)" }, { "Pt", "Platinum (78)" },
            { "Au", "Gold (79)" }, { "Hg", "Mercury (80)" }, { "Pb", "Lead (82)" }, { "Ra", "Radium (88)" },
            { "U", "Uranium (92)" },
        },
    },
}

-- progress for one deck: box[i] in 1..5 per card, round counter for Leitner scheduling
local function freshProgress(d)
    local p = { round = 0, box = {} }
    for i = 1, #d.cards do p.box[i] = 1 end
    return p
end

local function validProgress(d, p)
    if type(p) ~= "table" or type(p.box) ~= "table" or #p.box ~= #d.cards or type(p.round) ~= "number" then
        return false
    end
    for i = 1, #d.cards do
        local b = p.box[i]
        if type(b) ~= "number" or b < 1 or b > NBOX then return false end
    end
    return true
end

-- Leitner: a card in box b is due every 2^(b-1) rounds. Box 1 is due every round.
local function buildQueue(d, p)
    for _ = 1, 64 do
        local q = {}
        for i = 1, #d.cards do
            if p.round % (2 ^ (p.box[i] - 1)) == 0 then q[#q + 1] = i end
        end
        if #q > 0 then
            for i = #q, 2, -1 do
                local j = math.random(i)
                q[i], q[j] = q[j], q[i]
            end
            return q
        end
        p.round = p.round + 1
    end
    return {}
end

-- number of characters (UTF-8 aware), used to pick a font size for the card
local function charCount(s)
    return select(2, s:gsub("[^\128-\191]", ""))
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flashcards = function(on_close)
    math.randomseed(os.time())
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 34)
    local root
    local st = K.settings("flashcards")
    local progress = {}
    local deckIdx = 1
    local d, p, queue = nil, nil, {}
    local flipped = false

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("deck", deckIdx)
            st:saveSetting("progress", progress)
            st:flush()
        end)
    end

    if st then
        local saved = st:readSetting("deck")
        if type(saved) == "number" and saved >= 1 and saved <= #DECKS then deckIdx = saved end
        local sp = st:readSetting("progress")
        if type(sp) == "table" then progress = sp end
    end

    local function updateStatus()
        local counts = { 0, 0, 0, 0, 0 }
        for i = 1, #d.cards do counts[p.box[i]] = counts[p.box[i]] + 1 end
        if counts[NBOX] == #d.cards then
            status.set(d.name .. "   Deck mastered! Tap Reset to start again")
        else
            status.set(string.format("%s   Boxes: 1:%d 2:%d 3:%d 4:%d 5:%d",
                d.name, counts[1], counts[2], counts[3], counts[4], counts[5]))
        end
    end

    local function loadDeck(i)
        deckIdx = i
        d = DECKS[i]
        p = progress[d.key]
        if not validProgress(d, p) then
            p = freshProgress(d)
            progress[d.key] = p
        end
        queue = buildQueue(d, p)
        flipped = false
        save()
        updateStatus()
    end

    local function paintCard(self, bb, x, y)
        bb:paintRect(x, y, L.W, L.board, WHITE)
        local cx, cy = x + L.side, y + 20
        local cw, ch = L.W - 2 * L.side, L.board - 40
        bb:paintBorder(cx, cy, cw, ch, 5, BLACK)
        if #queue == 0 then return end
        local card = d.cards[queue[1]]
        local text = flipped and card[2] or card[1]
        local n = charCount(text)
        local px = n <= 10 and 120 or (n <= 16 and 84 or 60)
        K.drawText(bb, flipped and d.to or d.from, 36, cx, cy + 30, cw, 60)
        K.drawText(bb, text, px, cx + 20, cy + 100, cw - 40, ch - 200, false, flipped)
        K.drawText(bb, flipped and "Mark it below" or "Tap the card to flip", 34, cx, cy + ch - 90, cw, 60)
    end

    local function onTap()
        flipped = not flipped
        root:refresh()
    end

    local function grade(correct)
        if not flipped then
            status.set("Tap the card to see the answer first")
            root:refresh()
            return
        end
        local i = table.remove(queue, 1)
        if correct then
            p.box[i] = math.min(p.box[i] + 1, NBOX)
        else
            p.box[i] = 1
        end
        flipped = false
        if #queue == 0 then
            p.round = p.round + 1
            queue = buildQueue(d, p)
        end
        save()
        updateStatus()
        root:refresh()
    end

    local board = K.board(L.W, L.board, paintCard, onTap)
    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local rowW = L.W - 2 * L.side
    local row1 = K.row({
        { text = "Knew it", callback = function() grade(true) end },
        { text = "Missed", callback = function() grade(false) end },
    }, rowW, L.btn, L.gap, 36)
    local row2 = K.row({
        { text = "Next deck", callback = function()
            loadDeck(deckIdx % #DECKS + 1)
            root:refresh(true)
        end },
        { text = "Reset", callback = function()
            progress[d.key] = nil
            loadDeck(deckIdx)
            root:refresh(true)
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, rowW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Flashcards", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    loadDeck(deckIdx)
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_flashcards", is_doc_only = false }
